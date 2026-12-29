#include <ApplicationServices/ApplicationServices.h>
#include <Carbon/Carbon.h>
#include <objc/message.h>
#include <cstring>
static void tick(CFRunLoopTimerRef, void*) {}
static void ax(AXObserverRef, AXUIElementRef, CFStringRef, void*) {}
int main(){
#ifdef UI
  id app=((id(*)(id,SEL))objc_msgSend)((id)objc_getClass("NSApplication"),sel_registerName("sharedApplication"));
  ((bool(*)(id,SEL,long))objc_msgSend)(app,sel_registerName("setActivationPolicy:"),1);
#endif
  AXObserverRef o=nullptr; AXObserverCreate(getpid(),ax,&o);
  CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(o),kCFRunLoopDefaultMode);
  EventHotKeyRef h; RegisterEventHotKey(80,0x1B00,{0x776d7072,1},GetApplicationEventTarget(),0,&h);
  CFRunLoopTimerContext c{}; auto t=CFRunLoopTimerCreate(0,CFAbsoluteTimeGetCurrent()+3600,3600,0,0,tick,&c);
  CFRunLoopAddTimer(CFRunLoopGetMain(),t,kCFRunLoopDefaultMode);
  CFRunLoopRunInMode(kCFRunLoopDefaultMode,40,false);
}
