(() => {
  if (window !== window.top) return;
  let node, port, previous, timer;
  function unlink() {
    if(port) port.disconnect();
    port=null; previous=null;
    clearInterval(timer);
  }
  function read() {
    const url = new URL(location.href);
    const id = url.searchParams.get("v") || url.pathname.match(/^\/(?:shorts|live)\/([\w-]{11})/)?.[1];
    const video = document.querySelector("video.html5-main-video") || document.querySelector("video");
    if (!video || !id || !/^[\w-]{11}$/.test(id)) { unlink(); return; }
    if (node !== video) {
      if(node) for (const key of events) node.removeEventListener(key, read);
      node = video;
      for (const key of events) node.addEventListener(key, read);
    }
    if (!port) {
      try { port=chrome.runtime.connect({name:"youtube"}); } catch {return;}
      const conn = port;
      port.onDisconnect.addListener(()=>{if (conn===port) {port=null;previous=null;clearInterval(timer);setTimeout(read,1800)}});
      port.onMessage.addListener(({action, id:target, seconds})=>{
        if (!node) return;
        if(action==="Seek") {
          const current = new URL(location.href);
          const selected = current.searchParams.get("v") || current.pathname.match(/^\/(?:shorts|live)\/([\w-]{11})/)?.[1];
          if (target === selected && Number.isFinite(seconds) && seconds >= 0 &&
              Number.isFinite(node.duration) && seconds < node.duration) node.currentTime = seconds;
        } else if(action==="PlPs") {
          if (node.paused) node.play().catch(()=>{}); else node.pause();
        } else if(action==="Next") {
          document.querySelector(".ytp-next-button:not([aria-disabled=true]),ytmusic-player-bar .next-button")?.click();
        } else if(action==="Prev") {
          const back=document.querySelector(".ytp-prev-button:not([aria-disabled=true]),ytmusic-player-bar .previous-button");
          if (node.currentTime>4 || !back || !back.offsetWidth) node.currentTime=0; else back.click();
        }
      });
      timer=setInterval(()=>{if(node&&!node.paused) read()},12000);
    }
    const title=document.querySelector('ytd-watch-metadata h1 yt-formatted-string,ytmusic-player-bar .title')?.textContent.trim() || document.title.replace(/ - YouTube( Music)?$/,"");
    const artist=document.querySelector("ytd-watch-metadata #channel-name a,ytmusic-player-bar .byline")?.textContent.trim() || "YouTube";
    const data={id,title:title.slice(0,280),artist:artist.slice(0,140),playing:!node.paused&&!node.ended,
      position:Math.floor(node.currentTime||0),duration:Number.isFinite(node.duration)?Math.floor(node.duration):0,time:Date.now()};
    const key=JSON.stringify({...data,time:0});
    if (key!==previous) { port.postMessage(data);previous=key; }
  }
  const events=["playing","pause","ended","seeked","loadedmetadata","durationchange"];
  for (const ev of ["yt-navigate-finish","yt-page-data-updated","yt-player-updated","ytmusic-navigate-finish"]) {
    document.addEventListener(ev,()=>{setTimeout(read,500);setTimeout(read,1800)});
  }
  window.addEventListener("pagehide",unlink);
  window.addEventListener("pageshow",read);
  document.addEventListener("playing", read, true);
  document.addEventListener("loadedmetadata", read, true);
  read();setTimeout(read,1500);
})();
