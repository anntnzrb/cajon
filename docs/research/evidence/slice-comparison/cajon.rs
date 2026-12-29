use std::collections::{BTreeSet, HashMap};
use std::ffi::c_void;
use std::io::{self, BufRead, Write};
use std::ptr::{NonNull, null_mut};

use objc2::MainThreadMarker;
use objc2_app_kit::{NSApplication, NSApplicationActivationPolicy};
use objc2_application_services::{AXError, AXObserver, AXUIElement, AXValue, AXValueType};
use objc2_core_foundation::{CFRunLoop, CFString, CGPoint, kCFRunLoopDefaultMode};
use serde::Serialize;

// core

#[derive(Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize)]
struct WindowId(u32);

struct Window {
    id: WindowId,
    app_id: String,
    title: String,
    workspace: String,
}

#[derive(Clone, Copy, Serialize)]
#[serde(rename_all = "snake_case")]
enum Error {
    BadCommand,
    InvalidWorkspace,
    WindowNotFound,
    NoFocusedWindow,
    NoPreviousWorkspace,
}

enum Command {
    Open { id: WindowId, app_id: String, title: String },
    Close(WindowId),
    Focused(WindowId),
    Workspace(String),
    Previous,
    Send { name: String, window: Option<WindowId> },
    Focus(WindowId),
    State,
}

#[derive(Serialize)]
#[serde(rename_all = "snake_case")]
enum Kind {
    Restore,
    Focus,
    Park,
}

#[derive(Serialize)]
struct Action {
    r#do: Kind,
    window: WindowId,
}

impl Kind {
    fn on(self, window: WindowId) -> Action {
        Action { r#do: self, window }
    }
}

fn rule(app_id: &str) -> Option<&'static str> {
    match app_id {
        "org.mozilla.firefox" | "com.brave.Browser" => Some("1"),
        "so.stencil.tern" => Some("2"),
        "net.whatsapp.WhatsApp" => Some("4"),
        _ => None,
    }
}

fn workspace_name(text: &str) -> Result<String, Error> {
    let valid = text.bytes().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-');
    if !valid || !(1..=32).contains(&text.len()) || text == "previous" {
        return Err(Error::InvalidWorkspace);
    }
    Ok(text.to_owned())
}

fn window_id(text: &str) -> Result<WindowId, Error> {
    text.parse().map(WindowId).map_err(|_| Error::BadCommand)
}

fn parse(line: &str) -> Result<Command, Error> {
    let words: Vec<&str> = line.splitn(4, ' ').collect();
    Ok(match words[..] {
        ["open", id, app_id, title] => {
            Command::Open { id: window_id(id)?, app_id: app_id.to_owned(), title: title.to_owned() }
        }
        ["close", id] => Command::Close(window_id(id)?),
        ["focused", id] => Command::Focused(window_id(id)?),
        ["workspace", "previous"] => Command::Previous,
        ["workspace", name] => Command::Workspace(workspace_name(name)?),
        ["send", name] => Command::Send { name: workspace_name(name)?, window: None },
        ["send", name, "--window", id] => {
            Command::Send { name: workspace_name(name)?, window: Some(window_id(id)?) }
        }
        ["focus", id] => Command::Focus(window_id(id)?),
        ["state"] => Command::State,
        _ => return Err(Error::BadCommand),
    })
}

struct State {
    windows: HashMap<WindowId, Window>,
    active: String,
    previous: Option<String>,
    /// Most recently focused first.
    recent: Vec<WindowId>,
    focused: Option<WindowId>,
}

impl State {
    fn new() -> Self {
        State { windows: HashMap::new(), active: "1".into(), previous: None, recent: vec![], focused: None }
    }

    fn apply(&mut self, command: Command) -> Result<Vec<Action>, Error> {
        Ok(match command {
            Command::State => vec![],
            Command::Open { id, app_id, title } => {
                let workspace = rule(&app_id).unwrap_or(&self.active).to_owned();
                let visible = workspace == self.active;
                self.windows.insert(id, Window { id, app_id, title, workspace });
                if !visible {
                    return Ok(vec![Kind::Park.on(id)]);
                }
                self.touch(id);
                vec![]
            }
            Command::Focused(id) => {
                self.find(id)?;
                self.touch(id);
                vec![]
            }
            Command::Close(id) => {
                self.windows.remove(&id).ok_or(Error::WindowNotFound)?;
                self.recent.retain(|&x| x != id);
                if self.focused == Some(id) { self.focus_next() } else { vec![] }
            }
            Command::Workspace(name) => self.switch_to(&name),
            Command::Previous => {
                let name = self.previous.clone().ok_or(Error::NoPreviousWorkspace)?;
                self.switch_to(&name)
            }
            Command::Focus(id) => {
                let workspace = self.find(id)?.workspace.clone();
                self.touch(id);
                if workspace == self.active { vec![Kind::Focus.on(id)] } else { self.switch_to(&workspace) }
            }
            Command::Send { name, window } => {
                let id = window.or(self.focused).ok_or(Error::NoFocusedWindow)?;
                let window = self.windows.get_mut(&id).ok_or(Error::WindowNotFound)?;
                if window.workspace == name {
                    return Ok(vec![]);
                }
                let arrives = name == self.active;
                let from = std::mem::replace(&mut window.workspace, name);
                if arrives {
                    return Ok(vec![Kind::Restore.on(id)]);
                }
                if from != self.active {
                    return Ok(vec![]);
                }
                let mut actions = if self.focused == Some(id) { self.focus_next() } else { vec![] };
                actions.push(Kind::Park.on(id));
                actions
            }
        })
    }

    fn find(&self, id: WindowId) -> Result<&Window, Error> {
        self.windows.get(&id).ok_or(Error::WindowNotFound)
    }

    fn touch(&mut self, id: WindowId) {
        self.recent.retain(|&x| x != id);
        self.recent.insert(0, id);
        self.focused = Some(id);
    }

    fn focus_next(&mut self) -> Vec<Action> {
        let visible = |id: &WindowId| self.windows.get(id).is_some_and(|w| w.workspace == self.active);
        self.focused = self.recent.iter().copied().find(visible);
        self.focused.map(|id| Kind::Focus.on(id)).into_iter().collect()
    }

    fn ids_in(&self, workspace: &str) -> Vec<WindowId> {
        let mut ids: Vec<_> = self.windows.values().filter(|w| w.workspace == workspace).map(|w| w.id).collect();
        ids.sort();
        ids
    }

    /// Arriving windows come back and take focus before leaving ones are parked.
    fn switch_to(&mut self, name: &str) -> Vec<Action> {
        if name == self.active {
            return vec![];
        }
        let leaving = self.ids_in(&self.active);
        let mut actions: Vec<_> = self.ids_in(name).into_iter().map(|id| Kind::Restore.on(id)).collect();
        self.previous = Some(std::mem::replace(&mut self.active, name.to_owned()));
        actions.extend(self.focus_next());
        actions.extend(leaving.into_iter().map(|id| Kind::Park.on(id)));
        actions
    }
}

// JSON

#[derive(Serialize)]
struct WindowView<'a> {
    id: WindowId,
    app_id: &'a str,
    title: &'a str,
    workspace: &'a str,
    parked: bool,
    focused: bool,
}

#[derive(Serialize)]
struct StateView<'a> {
    active: &'a str,
    previous: Option<&'a str>,
    focused: Option<WindowId>,
    workspaces: BTreeSet<&'a str>,
    windows: Vec<WindowView<'a>>,
}

#[derive(Serialize)]
#[serde(untagged)]
enum Reply<'a> {
    Done { ok: bool, actions: Vec<Action>, state: StateView<'a> },
    Failed { ok: bool, error: Error },
}

impl State {
    fn view(&self) -> StateView<'_> {
        let mut windows: Vec<_> = self
            .windows
            .values()
            .map(|w| WindowView {
                id: w.id,
                app_id: &w.app_id,
                title: &w.title,
                workspace: &w.workspace,
                parked: w.workspace != self.active,
                focused: self.focused == Some(w.id),
            })
            .collect();
        windows.sort_by_key(|w| w.id);
        let workspaces = windows.iter().map(|w| w.workspace).chain([self.active.as_str()]).collect();
        StateView { active: &self.active, previous: self.previous.as_deref(), focused: self.focused, workspaces, windows }
    }
}

fn reply<'a>(line: &str, state: &'a mut State) -> Reply<'a> {
    match parse(line).and_then(|command| state.apply(command)) {
        Ok(actions) => Reply::Done { ok: true, actions, state: state.view() },
        Err(error) => Reply::Failed { ok: false, error },
    }
}

// macOS

#[repr(C)]
struct HotKeyId {
    signature: u32,
    id: u32,
}

#[repr(C)]
struct EventType {
    class: u32,
    kind: u32,
}

type Handler = extern "C" fn(*mut c_void, *mut c_void, *mut c_void) -> i32;

#[link(name = "Carbon", kind = "framework")]
unsafe extern "C" {
    fn GetApplicationEventTarget() -> *mut c_void;
    fn InstallEventHandler(
        target: *mut c_void, handler: Handler, count: usize, kinds: *const EventType, context: *mut c_void, out: *mut *mut c_void,
    ) -> i32;
    fn RegisterEventHotKey(code: u32, modifiers: u32, id: HotKeyId, target: *mut c_void, options: u32, out: *mut *mut c_void) -> i32;
}

unsafe extern "C-unwind" fn on_event(_: NonNull<AXObserver>, _: NonNull<AXUIElement>, name: NonNull<CFString>, _: *mut c_void) {
    // SAFETY: macOS passes a valid string for the duration of the call.
    println!("event {}", unsafe { name.as_ref() });
}

extern "C" fn on_shortcut(_: *mut c_void, _: *mut c_void, _: *mut c_void) -> i32 {
    println!("shortcut");
    0
}

fn move_window(window: &AXUIElement, mut to: CGPoint) -> AXError {
    // SAFETY: the pointer is a CGPoint, as `AXValueType::CGPoint` promises, and is copied.
    let Some(value) = (unsafe { AXValue::new(AXValueType::CGPoint, NonNull::from(&mut to).cast()) }) else {
        return AXError::Failure;
    };
    // SAFETY: both arguments are live CoreFoundation objects.
    unsafe { window.set_attribute_value(&CFString::from_static_str("AXPosition"), &value) }
}

/// Wires one app observer, one shortcut and the menu bar text, then runs for `seconds`.
fn run_shell(main: MainThreadMarker, seconds: f64) {
    NSApplication::sharedApplication(main).setActivationPolicy(NSApplicationActivationPolicy::Accessory);
    let pid = std::process::id() as i32;
    // SAFETY: every pointer passed below is live for the call, and the callbacks have the declared C signatures.
    unsafe {
        let app = AXUIElement::new_application(pid);
        app.set_messaging_timeout(0.25);
        let mut observer = null_mut();
        let created = AXObserver::create(pid, Some(on_event), NonNull::from(&mut observer));
        if let Some(observer) = NonNull::new(observer) {
            let observer = observer.as_ref();
            observer.add_notification(&app, &CFString::from_static_str("AXFocusedWindowChanged"), null_mut());
            if let Some(run_loop) = CFRunLoop::main() {
                run_loop.add_source(Some(&observer.run_loop_source()), kCFRunLoopDefaultMode);
            }
        }
        let target = GetApplicationEventTarget();
        InstallEventHandler(target, on_shortcut, 1, &EventType { class: 0x6b65_7962, kind: 5 }, null_mut(), null_mut());
        let mut key = null_mut();
        let registered = RegisterEventHotKey(80, 0x1b00, HotKeyId { signature: 0x636a_6f6e, id: 1 }, target, 0, &mut key);
        println!("observer {} shortcut {registered} move {}", created.0, move_window(&app, CGPoint::ZERO).0);
        CFRunLoop::run_in_mode(kCFRunLoopDefaultMode, seconds, false);
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().collect();
    if let [_, flag, seconds] = &args[..] && flag == "--shell" {
        run_shell(MainThreadMarker::new().ok_or("not on the main thread")?, seconds.parse()?);
        return Ok(());
    }
    let mut state = State::new();
    let mut out = io::stdout().lock();
    for line in io::stdin().lock().lines() {
        serde_json::to_writer(&mut out, &reply(&line?, &mut state))?;
        out.write_all(b"\n")?;
    }
    Ok(())
}
