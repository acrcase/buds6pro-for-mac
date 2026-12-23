const slots = new Map();
let native, selected, retryAt=0;
function sync() {
  selected = [...slots.entries()].filter(([_,v])=>v).sort((a,b)=>Number(b[1].playing)-Number(a[1].playing)||b[1].time-a[1].time)[0];
  if (!selected) { if(native)native.disconnect();native=null;return; }
  if(!native) {
    if(Date.now()<retryAt) return;
    native=chrome.runtime.connectNative("local.buds6proformac.youtube");
    const conn=native;
    native.onDisconnect.addListener(()=>{if(conn===native){native=null;retryAt=Date.now()+5000;if(slots.size)setTimeout(sync,5500)} void chrome.runtime.lastError;});
    native.onMessage.addListener(msg=>{
      if (!selected) return;
      const validSeek = msg.action === "Seek" && selected[1].id === msg.id &&
        Number.isFinite(msg.seconds) && msg.seconds >= 0 && msg.seconds < selected[1].duration;
      if (validSeek || ["PlPs", "Prev", "Next"].includes(msg.action)) selected[0].postMessage(msg);
    });
  }
  native.postMessage(selected[1]);
}
chrome.runtime.onConnect.addListener(port=>{
  if(port.name!=="youtube" || !/^https:\/\/(www|music)\.youtube\.com\//.test(port.sender?.url || "") || port.sender?.tab?.incognito) return;
  port.onMessage.addListener(data=>{slots.set(port,data);sync();});
  port.onDisconnect.addListener(()=>{slots.delete(port);sync();});
});
