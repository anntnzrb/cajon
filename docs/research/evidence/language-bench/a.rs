use std::ffi::{c_void,c_char,CStr}; use std::ptr::*;
type P=*mut c_void;
#[repr(C)] struct Id{s:u32,i:u32}
#[repr(C)] struct Ctx{v:isize,i:P,r:P,l:P,d:P}
#[link(name="ApplicationServices",kind="framework")] #[link(name="Carbon",kind="framework")] #[link(name="AppKit",kind="framework")] #[link(name="objc")]
unsafe extern "C"{
 fn AXObserverCreate(p:i32,cb:extern "C" fn(P,P,P,P),o:*mut P)->i32; fn AXObserverGetRunLoopSource(o:P)->P;
 fn RegisterEventHotKey(c:u32,m:u32,i:Id,t:P,o:u32,h:*mut P)->i32; fn GetApplicationEventTarget()->P;
 fn CFRunLoopGetMain()->P; fn CFRunLoopAddSource(l:P,s:P,m:P); fn CFRunLoopAddTimer(l:P,t:P,m:P);
 fn CFRunLoopTimerCreate(a:P,t:f64,e:f64,f:u64,o:isize,cb:extern "C" fn(P,P),c:*mut Ctx)->P; fn CFAbsoluteTimeGetCurrent()->f64;
 fn CFRunLoopRunInMode(m:P,s:f64,r:u8)->i32; static kCFRunLoopDefaultMode:P;
 fn objc_getClass(n:*const c_char)->P; fn sel_registerName(n:*const c_char)->P; fn objc_msgSend();
}
extern "C" fn ax(_:P,_:P,_:P,_:P){} extern "C" fn tick(_:P,_:P){}
fn s(x:&CStr)->P{unsafe{sel_registerName(x.as_ptr())}}
fn main(){unsafe{
 if cfg!(ui){
  let f:extern "C" fn(P,P)->P=std::mem::transmute(objc_msgSend as *const ()); let g:extern "C" fn(P,P,isize)->bool=std::mem::transmute(objc_msgSend as *const ());
  let a=f(objc_getClass(c"NSApplication".as_ptr()),s(c"sharedApplication")); g(a,s(c"setActivationPolicy:"),1);}
 let mut o:P=null_mut(); AXObserverCreate(std::process::id() as i32,ax,&mut o);
 CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(o),kCFRunLoopDefaultMode);
 let mut h:P=null_mut(); RegisterEventHotKey(80,0x1B00,Id{s:1,i:1},GetApplicationEventTarget(),0,&mut h);
 let mut c=Ctx{v:0,i:null_mut(),r:null_mut(),l:null_mut(),d:null_mut()};
 let t=CFRunLoopTimerCreate(null_mut(),CFAbsoluteTimeGetCurrent()+3600.0,3600.0,0,0,tick,&mut c);
 CFRunLoopAddTimer(CFRunLoopGetMain(),t,kCFRunLoopDefaultMode);
 CFRunLoopRunInMode(kCFRunLoopDefaultMode,40.0,0);
}}
