import Foundation

/// The page a phone opens from the QR code. One file, no outside resources:
/// the phone only ever talks to this Mac. Kept as a string so the app needs
/// no resource bundle (`swift build` products and the bundled app serve the
/// same bytes).
///
/// Two modes: "交给自由飞" sends a task to the agent, "打字到电脑" types
/// what is dictated on the phone at the Mac's caret.
///
/// The pairing flow and the whole typing mode (pause-then-send, the queue
/// that retries with the same id, correcting text that is already on the
/// Mac, the calm connection indicator) are ported from VoiceBridge-CC's
/// web/index.html: MIT, Copyright (c) 2026 diegoyleowu and Copyright (c)
/// 2026 hllqkb (VoiceBridge-CC modifications); see
/// docs/licenses/VoiceBridge-LICENSE.txt. Unlike there, the pairing key
/// never leaves the phone: every request is signed with it.
enum PhoneRemotePage {
    static let data = Data(html.utf8)

    static let html = #"""
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="format-detection" content="telephone=no">
<meta name="theme-color" content="#1E6FFF">
<title>自由飞 · 手机遥控</title>
<style>
:root{--blue:#1E6FFF;--blue-press:#1657CC;--on-blue:#fff;--blue-soft:#EAF1FF;--bg:#F3F6FB;--card:#fff;--ink:#0F1B2D;--ink2:#5B6779;--ink3:#96A0B0;--line:#E3E8F0;--red:#E5484D;--red-press:#C13539;--green:#18A058;--amber:#D98A00}
@media (prefers-color-scheme:dark){:root{--blue:#57A0FF;--blue-press:#3D8AF0;--on-blue:#061633;--blue-soft:#14264A;--bg:#0B1220;--card:#141C2B;--ink:#EEF2F8;--ink2:#A3AEC0;--ink3:#6B778A;--line:#243044}}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 -apple-system,BlinkMacSystemFont,"PingFang SC","HarmonyOS Sans SC","Microsoft YaHei",sans-serif;-webkit-text-size-adjust:100%}
body{min-height:100vh;padding:0 16px calc(120px + env(safe-area-inset-bottom))}
header{display:flex;align-items:center;gap:10px;padding:calc(14px + env(safe-area-inset-top)) 2px 12px}
.mark{width:30px;height:30px;border-radius:9px;background:var(--blue);display:grid;place-items:center;flex:none}
.mark svg{width:18px;height:18px;fill:var(--on-blue)}
h1{font-size:17px;margin:0;font-weight:650;letter-spacing:.2px}
.link{margin-left:auto;font-size:12px;color:var(--ink2);display:flex;align-items:center;gap:6px}
.dot{width:8px;height:8px;border-radius:50%;background:var(--ink3)}
.link.on .dot{background:var(--green)}
.link.off .dot{background:var(--red)}
.link.wait .dot{background:var(--amber)}
.link span:last-child{max-width:38vw;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.seg{display:flex;background:var(--line);border-radius:12px;padding:3px;margin-bottom:12px}
.seg button{flex:1;min-height:40px;border-radius:10px;background:transparent;color:var(--ink2);font-size:15px;position:relative}
.seg button.on{background:var(--card);color:var(--ink);box-shadow:0 1px 2px rgba(0,0,0,.12)}
.seg button.alert:after{content:"";position:absolute;top:8px;right:14px;width:8px;height:8px;border-radius:50%;background:var(--amber)}
.seg.small{margin:0;padding:2px;border-radius:9px}
.seg.small button{min-height:32px;min-width:44px;padding:0 6px;font-size:13px;border-radius:7px}
.msg{font-size:13px;color:var(--ink2);min-height:20px;margin:0 2px 8px}
.msg.note{color:var(--amber)}
.msg.good{color:var(--green)}
.chips{display:flex;align-items:center;gap:8px;margin:8px 0 10px}
.chip{min-height:34px;padding:0 12px;border-radius:17px;background:var(--bg);border:1px solid var(--line);color:var(--ink2);font-size:13px;font-weight:500}
.count{margin-left:auto;font-size:12px;color:var(--ink3);font-variant-numeric:tabular-nums}
.pending{list-style:none;margin:0 0 12px;padding:0;font-size:14px;color:var(--ink2)}
.pending li{padding:6px 2px;display:flex;gap:8px;word-break:break-word}
.badge{flex:none;font-size:11px;font-weight:600;padding:2px 8px;border-radius:9px;background:var(--blue-soft);color:var(--blue);align-self:flex-start}
.badge.queued{background:rgba(217,138,0,.14);color:var(--amber)}
.ended .badge{background:var(--bg);color:var(--ink2)}
.meta{display:flex;align-items:center;gap:8px;margin-bottom:8px;font-size:12px;color:var(--ink2)}
.meta .app{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.textbtn{min-height:32px;padding:0 4px;background:transparent;color:var(--blue);font-size:13px;font-weight:500;margin-left:auto;flex:none}
.textbtn+.textbtn{margin-left:8px}
#sess{min-height:60px}
.sync{font-size:12px;color:var(--ink3);margin-top:6px}
.empty{font-size:13px;color:var(--ink3);margin:0 2px 12px}
.sechead{display:flex;align-items:center;margin:4px 2px 8px;font-size:13px;color:var(--ink2)}
.entry .body{font-size:15px;white-space:pre-wrap;word-break:break-word;display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}
.entry.open .body{display:block}
.entry .foot{display:flex;justify-content:flex-end;margin-top:4px}
.set{display:flex;align-items:center;gap:12px;padding:10px 0;border-top:1px solid var(--line)}
.set:first-child{border-top:0;padding-top:0}
.set:last-child{padding-bottom:0}
.set div{flex:1;font-size:15px}
.set small{display:block;font-size:12px;color:var(--ink3)}
.switch{flex:none;width:52px;min-height:32px;height:32px;border-radius:16px;background:var(--line);padding:0;position:relative;transition:background .15s}
.switch:after{content:"";position:absolute;left:3px;top:3px;width:26px;height:26px;border-radius:50%;background:#fff;box-shadow:0 1px 2px rgba(0,0,0,.25);transition:transform .15s}
.switch[aria-checked=true]{background:var(--blue)}
.switch[aria-checked=true]:after{transform:translateX(20px)}
body.typing{padding-bottom:calc(24px + env(safe-area-inset-bottom))}
body.typing.agentbusy{padding-bottom:calc(120px + env(safe-area-inset-bottom))}
body.typing:not(.agentbusy) .stopbar{display:none}
.card{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:16px;margin-bottom:12px}
.phase{display:flex;align-items:center;gap:10px}
.phase b{font-size:22px;font-weight:650}
.lamp{width:12px;height:12px;border-radius:50%;background:var(--ink3);flex:none}
.p-thinking .lamp,.p-working .lamp,.p-starting .lamp{background:var(--blue);animation:pulse 1.1s ease-in-out infinite}
.p-waiting .lamp{background:var(--amber);animation:pulse 1.1s ease-in-out infinite}
.p-done .lamp{background:var(--green)}
.p-failed .lamp{background:var(--red)}
@keyframes pulse{50%{opacity:.35;transform:scale(.8)}}
@media (prefers-reduced-motion:reduce){.lamp{animation:none!important}}
.time{margin-left:auto;font-size:13px;color:var(--ink2);font-variant-numeric:tabular-nums}
.task{margin-top:8px;font-size:15px;color:var(--ink);word-break:break-word}
.steps{margin:8px 0 0;padding:0;list-style:none;font-size:13px;color:var(--ink2)}
.steps li{padding:2px 0 2px 14px;position:relative;word-break:break-word}
.steps li:before{content:"";position:absolute;left:2px;top:11px;width:5px;height:5px;border-radius:50%;background:var(--ink3)}
.answer{margin-top:12px;padding:12px;border-radius:12px;background:var(--blue-soft);font-size:15px;white-space:pre-wrap;word-break:break-word}
.answer.bad{background:rgba(229,72,77,.12)}
.answer small{display:block;font-size:12px;color:var(--ink2);margin-bottom:4px}
.confirm{border-color:var(--amber)}
.confirm p{margin:6px 0 12px;font-size:16px;word-break:break-word}
.confirm small{color:var(--ink2);font-size:13px}
.row{display:flex;gap:10px}
button{font:inherit;border:0;border-radius:12px;min-height:48px;padding:0 16px;font-weight:600;cursor:pointer;touch-action:manipulation}
button:disabled{opacity:.45}
.primary{background:var(--blue);color:var(--on-blue);flex:1}
.primary:active{background:var(--blue-press)}
.plain{background:var(--bg);color:var(--ink);border:1px solid var(--line);flex:1}
textarea{width:100%;min-height:104px;resize:none;border:1px solid var(--line);border-radius:12px;padding:12px;font:inherit;font-size:17px;background:var(--bg);color:var(--ink);outline:none;-webkit-appearance:none}
textarea:focus{border-color:var(--blue)}
.hint{font-size:12px;color:var(--ink3);margin:8px 2px 10px}
.mode{font-size:12px;color:var(--ink2);margin-top:10px}
.note{font-size:13px;color:var(--red);min-height:18px;margin:8px 2px 0}
.stopbar{position:fixed;left:0;right:0;bottom:0;padding:12px 16px calc(12px + env(safe-area-inset-bottom));background:linear-gradient(to top,var(--bg) 70%,transparent)}
.stop{width:100%;min-height:60px;border-radius:16px;background:var(--red);color:#fff;font-size:19px;letter-spacing:2px}
.stop:active{background:var(--red-press)}
.unpaired{display:none;text-align:center;padding:48px 8px;color:var(--ink2)}
.unpaired b{display:block;color:var(--ink);font-size:18px;margin-bottom:8px}
body.nokey .unpaired{display:block}
body.nokey main,body.nokey .stopbar,body.nokey .seg{display:none}
[hidden]{display:none!important}
</style>
</head>
<body>
<header>
  <div class="mark"><svg viewBox="0 0 24 24"><path d="M21.5 2.5 2.8 9.6c-.8.3-.8 1.4 0 1.7l6.9 2.4 2.4 6.9c.3.8 1.4.8 1.7 0z"/></svg></div>
  <h1>自由飞 · 手机遥控</h1>
  <div class="link" id="link"><span class="dot"></span><span id="linkText">连接中</span></div>
</header>
<div class="unpaired">
  <b>还没有配对</b>
  请在电脑上打开自由飞，打开“手机遥控”，再用手机扫一次二维码。<br>手机和电脑要连同一个 Wi-Fi。
</div>
<nav class="seg" id="modeSeg" aria-label="模式">
  <button data-mode="agent" class="on">交给自由飞</button>
  <button data-mode="type">打字到电脑</button>
</nav>
<main id="agentView">
  <section class="card" id="statusCard">
    <div class="phase p-idle" id="phase"><span class="lamp"></span><b id="phaseText">连接中</b><span class="time" id="time"></span></div>
    <div class="task" id="task" hidden></div>
    <ul class="steps" id="steps" hidden></ul>
    <div class="answer" id="answer" hidden><small id="answerLabel">回答</small><span id="answerText"></span></div>
    <div class="mode" id="mode"></div>
  </section>
  <section class="card confirm" id="confirm" hidden>
    <small>电脑想执行这一步，等你确认（<span id="remain"></span>）</small>
    <p id="confirmText"></p>
    <div class="row">
      <button class="plain" id="deny">不执行</button>
      <button class="primary" id="allow">允许执行</button>
    </div>
  </section>
  <section class="card">
    <textarea id="text" placeholder="想让电脑做什么？" enterkeyhint="send" autocapitalize="off"></textarea>
    <div class="hint">点一下输入框，用手机键盘上的麦克风说话也可以。</div>
    <div class="row"><button class="primary" id="send">发送给电脑</button></div>
    <div class="note" id="note"></div>
  </section>
  <section class="card" id="receipt" hidden>
    <div class="mode" id="rcHead" style="margin-top:0"></div>
    <div class="task" id="rcAsk"></div>
    <div class="mode" id="rcSum"></div>
    <ul class="steps" id="rcRefused" hidden></ul>
    <div class="mode" id="rcMeta"></div>
  </section>
</main>
<main id="typeView" hidden>
  <div class="msg" id="msg" aria-live="polite"></div>
  <section class="card">
    <textarea id="draft" dir="auto" placeholder="点这里，再按手机键盘上的麦克风说话" autocapitalize="off"></textarea>
    <div class="chips">
      <button class="chip" id="undo">撤销</button><button class="chip" id="clear">清空</button><button class="chip" id="newline">换行</button>
      <span class="count" id="count"></span>
    </div>
    <div class="row"><button class="plain" id="paste">输入到电脑</button><button class="primary" id="enter">发送（回车）</button></div>
  </section>
  <ul class="pending" id="pending" hidden></ul>
  <section class="card entry" id="liveCard" hidden>
    <div class="meta"><span class="badge">正在编辑</span><span class="app" id="liveApp"></span><button class="textbtn" id="endSession">结束本段</button></div>
    <textarea id="sess" dir="auto" placeholder="直接修改，电脑同步更新" aria-label="电脑上的文字" autocapitalize="off"></textarea>
    <div class="sync" id="sync"></div>
  </section>
  <div class="empty" id="empty">先在电脑上点一下要输入的地方，再按手机键盘上的麦克风说话。说完停一下，文字会自动打到电脑的光标处；打过去的文字可以在这里直接改，电脑跟着改。电脑切了窗口或按了回车之后，这段文字就进历史，不能再改。</div>
  <section id="histSec" hidden>
    <div class="sechead"><b>历史</b><button class="textbtn" id="clearHist">清空</button></div>
    <div id="hist"></div>
  </section>
  <section class="card" id="typeSettings">
    <div class="set"><div>说完自动输入到电脑<small>关掉后，要自己点“输入到电脑”</small></div><button class="switch" id="autoSwitch" role="switch" aria-label="说完自动输入到电脑"></button></div>
    <div class="set" id="delayItem"><div>停顿多少秒后输入</div>
      <div class="seg small" id="delaySeg" style="flex:none"><button data-ms="500">0.5</button><button data-ms="800">0.8</button><button data-ms="1200">1.2</button><button data-ms="2000">2</button></div></div>
    <div class="set"><div>粘贴后恢复电脑剪贴板<small>输入完成约 1 秒后，把电脑上原来复制的内容放回去</small></div><button class="switch" id="clipSwitch" role="switch" aria-label="粘贴后恢复电脑剪贴板"></button></div>
    <div class="set"><div>连接状态<small id="setConn"></small></div><button class="chip" id="reconnect">重连</button></div>
  </section>
</main>
<div class="stopbar"><button class="stop" id="stop">停止</button></div>
<script>
(function(){
"use strict";
var K=[0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2];
function sha256(bytes){
  var h=[0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19];
  var l=bytes.length,n=((l+9+63)>>6)<<6,m=new Uint8Array(n);m.set(bytes);m[l]=0x80;
  var dv=new DataView(m.buffer);dv.setUint32(n-8,Math.floor(l/0x20000000));dv.setUint32(n-4,(l<<3)>>>0);
  var w=new Uint32Array(64);
  for(var i=0;i<n;i+=64){
    var t;
    for(t=0;t<16;t++)w[t]=dv.getUint32(i+t*4);
    for(t=16;t<64;t++){var x=w[t-15],y=w[t-2];
      w[t]=(w[t-16]+((x>>>7|x<<25)^(x>>>18|x<<14)^(x>>>3))+w[t-7]+((y>>>17|y<<15)^(y>>>19|y<<13)^(y>>>10)))>>>0;}
    var a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],k=h[7];
    for(t=0;t<64;t++){
      var t1=(k+((e>>>6|e<<26)^(e>>>11|e<<21)^(e>>>25|e<<7))+((e&f)^(~e&g))+K[t]+w[t])>>>0;
      var t2=(((a>>>2|a<<30)^(a>>>13|a<<19)^(a>>>22|a<<10))+((a&b)^(a&c)^(b&c)))>>>0;
      k=g;g=f;f=e;e=(d+t1)>>>0;d=c;c=b;b=a;a=(t1+t2)>>>0;}
    h=[(h[0]+a)>>>0,(h[1]+b)>>>0,(h[2]+c)>>>0,(h[3]+d)>>>0,(h[4]+e)>>>0,(h[5]+f)>>>0,(h[6]+g)>>>0,(h[7]+k)>>>0];
  }
  var out=new Uint8Array(32),o=new DataView(out.buffer);
  for(var j=0;j<8;j++)o.setUint32(j*4,h[j]);
  return out;
}
function utf8(s){
  if(window.TextEncoder)return new TextEncoder().encode(s);
  var e=unescape(encodeURIComponent(s)),u=new Uint8Array(e.length);
  for(var i=0;i<e.length;i++)u[i]=e.charCodeAt(i);
  return u;
}
function cat(a,b){var u=new Uint8Array(a.length+b.length);u.set(a);u.set(b,a.length);return u;}
function hmacHex(key,msg){
  var k=utf8(key);if(k.length>64)k=sha256(k);
  var ip=new Uint8Array(64),op=new Uint8Array(64);
  for(var i=0;i<64;i++){var v=i<k.length?k[i]:0;ip[i]=v^0x36;op[i]=v^0x5c;}
  var d=sha256(cat(op,sha256(cat(ip,utf8(msg))))),s="";
  for(var j=0;j<32;j++)s+=(d[j]<16?"0":"")+d[j].toString(16);
  return s;
}
window.__hmacHex=hmacHex;

function $(id){return document.getElementById(id);}
function rand(){var s="",c="abcdefghijklmnopqrstuvwxyz0123456789",a=new Uint8Array(16);
  if(window.crypto&&crypto.getRandomValues)crypto.getRandomValues(a);else for(var i=0;i<16;i++)a[i]=Math.random()*256;
  for(var j=0;j<16;j++)s+=c[a[j]%36];return s;}
function store(k,v){try{if(v===undefined)return localStorage.getItem(k);localStorage.setItem(k,v);}catch(e){}return null;}

var key=(location.hash||"").replace(/^#/,"");
if(/^[0-9a-f]{32}$/.test(key)){store("ffKey",key);try{history.replaceState(null,"",location.pathname);}catch(e){}}
else key=store("ffKey")||"";
if(!/^[0-9a-f]{32}$/.test(key)){document.body.className="nokey";$("linkText").textContent="未配对";return;}

var cid=rand(),boot="",lastN=0,chain=Promise.resolve(),lastStatus=null,busy=false;
// Connection state, calm by design: a short blip is not shown.
var up=false,everUp=false,downSince=Date.now(),authLost=false,attempts=0,lastRtt=0,reconnects=0;

function post(body,retried,timeout){
  var n=Math.max(Date.now(),lastN+1);lastN=n;
  var ctl=window.AbortController?new AbortController():null;
  var timer=setTimeout(function(){if(ctl)ctl.abort();},timeout||6000);
  return fetch("/api",{method:"POST",cache:"no-store",signal:ctl?ctl.signal:undefined,
    headers:{"Content-Type":"application/json","X-Cid":cid,"X-N":String(n),"X-Sig":hmacHex(key,boot+"\n"+cid+"\n"+n+"\n"+body)},body:body})
  .then(function(r){
    clearTimeout(timer);
    return r.json().catch(function(){return {};}).then(function(j){
      if(r.status===401){
        if(!retried&&j.boot){boot=j.boot;return post(body,true,timeout);}
        var e=new Error("auth");e.auth=true;throw e;
      }
      if(!r.ok){var x=new Error("http "+r.status);x.status=r.status;throw x;}
      return j;
    });
  },function(e){clearTimeout(timer);throw e;});
}
// One request at a time: the counter must reach the Mac in order.
// The browser keeps the connection to the Mac open between requests, so a
// poll does not wait for a new connection.
function call(args,timeout){
  var body=JSON.stringify(args);
  var p=chain.then(function(){
    var t0=Date.now();
    return post(body,false,timeout).then(function(j){
      lastRtt=Date.now()-t0;
      if(!up&&everUp)reconnects++;
      up=true;everUp=true;authLost=false;attempts=0;return j;
    },function(e){
      // An answer with an error code still means the Mac is there.
      if(e.auth)authLost=true;
      // The outage began when this request went out, not when it gave up.
      else if(!e.status&&up){up=false;downSince=t0;}
      throw e;
    });
  });
  chain=p.then(function(){},function(){});
  return p;
}
function link(state,text){$("link").className="link "+state;$("linkText").textContent=text;}
function renderConn(){
  var outage=up?0:Date.now()-downSince;
  var front=mode==="type"&&ty&&ty.front;
  if(authLost)link("off","配对失效");
  else if(up||(everUp&&outage<5000))link("on",front||"已连接");   // short blips stay invisible
  else if(outage<20000)link("wait",everUp?"重连中":"连接中");
  else link("off","连不上电脑");
  if(!up&&!authLost&&(outage>=5000||!everUp&&outage>=3000)){$("phaseText").textContent="连不上电脑";$("phase").className="phase p-idle";}
  $("setConn").textContent=authLost?"配对失效，请重新扫码":up?"已连接 · "+location.host+(lastRtt?" · "+lastRtt+" ms":"")+(reconnects?" · 重连 "+reconnects+" 次":""):"未连接 · "+location.host;
}
function fmt(s){var m=Math.floor(s/60),r=s%60;return m+":"+(r<10?"0":"")+r;}
function note(t){$("note").textContent=t||"";}

function show(s){
  lastStatus=s;
  $("phase").className="phase p-"+s.phase;
  $("phaseText").textContent=s.title;
  var t=s.task,active=t&&(t.state==="active"||t.state==="queued");
  $("time").textContent=active?fmt(t.seconds):"";
  $("task").hidden=!t;
  if(t)$("task").textContent=t.title;
  var lines=t?(t.steps||[]).slice():[];
  if(t&&!active)(t.notes||[]).forEach(function(x){if(lines.indexOf(x)<0)lines.push(x);});
  var ul=$("steps");ul.hidden=!lines.length;ul.textContent="";
  lines.forEach(function(x){var li=document.createElement("li");li.textContent=x;ul.appendChild(li);});
  $("answer").hidden=!s.answer;
  $("answer").className="answer"+(s.problem?" bad":"");
  $("answerLabel").textContent=s.problem?"出了什么问题":"回答";
  $("answerText").textContent=s.answer||"";
  $("mode").textContent=s.mode?"当前模式："+s.mode+"（在电脑上切换）":"";
  var c=s.confirm;
  $("confirm").hidden=!c;
  if(c){$("confirmText").textContent=c.summary;$("remain").textContent="剩 "+c.remaining+" 秒";$("confirm").dataset.id=c.id;}
  if(s.note)note(s.note);
  var r=s.receipt,box=$("receipt");box.hidden=!r;
  if(r){$("rcHead").textContent="上次回执："+r.status+" · "+fmt(r.seconds)+" · "+r.steps+" 步";
    $("rcAsk").textContent=r.request;$("rcSum").textContent=r.summary||"";
    $("rcMeta").textContent=(r.apps&&r.apps.length?"用到："+r.apps.join("、")+"　":"")+(r.model?"模型："+r.model:"");
    var rl=$("rcRefused");rl.hidden=!(r.refused&&r.refused.length);rl.textContent="";
    (r.refused||[]).forEach(function(x){var li=document.createElement("li");li.textContent="没执行："+x;rl.appendChild(li);});}
  var p=s.phase,acting=!!c||(p&&p!=="idle"&&p!=="done"&&p!=="stopped"&&p!=="failed");
  document.body.classList.toggle("agentbusy",!!acting);
  $("modeSeg").children[0].classList.toggle("alert",!!c&&mode==="type");
  if(s.typing)applyTyping(s.typing);
  renderConn();
  pump();
}
function fail(e){
  if(e&&e.auth){$("phaseText").textContent="配对码已更换";$("phase").className="phase p-failed";
    note("电脑上换过配对码，请重新扫码。");}
  renderConn();renderMsg();
}
var polling=false;
function poll(){
  if(document.hidden||busy||polling||pumping){schedule();return;}
  polling=true;
  call({action:"status"}).then(show,fail).then(function(){polling=false;schedule();});
}
var pollTimer=0;
function schedule(){
  clearTimeout(pollTimer);
  var p=lastStatus&&lastStatus.phase,quick=p&&p!=="idle"&&p!=="done"&&p!=="stopped"&&p!=="failed";
  var wait=quick?700:mode==="type"?1000:2000;
  // Down: try again soon, then more slowly.
  if(!up&&!authLost){wait=[250,500,1000,1500,2500][Math.min(attempts,4)];attempts++;}
  pollTimer=setTimeout(poll,wait);
}
// Back from the background or from another network: ask at once.
function wake(){if(authLost)return;attempts=0;clearTimeout(pollTimer);poll();}
function act(args,button){
  busy=true;if(button)button.disabled=true;
  return call(args).then(function(s){show(s);return s;},function(e){fail(e);if(!e.auth)note("没发出去，请再试一次。");throw e;})
    .then(function(s){busy=false;if(button)button.disabled=false;schedule();return s;},
          function(){busy=false;if(button)button.disabled=false;schedule();});
}
$("send").onclick=function(){
  var text=$("text").value.trim();
  if(!text){note("先说点什么或打几个字。");return;}
  if(text.length>4000){note("太长了，请分几次发。");return;}
  note("");
  var id=rand(),args={action:"send",text:text,id:id};
  // A retry carries the same id, so the Mac starts the task once.
  act(args,$("send")).then(function(s){if(s&&s.ok){$("text").value="";$("text").blur();}},function(){});
};
$("stop").onclick=function(){note("");act({action:"stop"},$("stop"));};
function answer(yes){
  var id=$("confirm").dataset.id||"";
  act({action:"confirm",confirm_id:id,approve:yes?"yes":"no"},yes?$("allow"):$("deny"));
}
$("allow").onclick=function(){answer(true);};
$("deny").onclick=function(){answer(false);};
document.addEventListener("visibilitychange",function(){if(!document.hidden)wake();});
window.addEventListener("online",wake);window.addEventListener("focus",wake);
window.addEventListener("pageshow",function(e){if(e.persisted)wake();});

// ---- 打字到电脑 (ported from VoiceBridge-CC web/index.html) ------------------------
var LS={get:function(k,d){try{var v=localStorage.getItem(k);return v==null?d:JSON.parse(v);}catch(e){return d;}},
        set:function(k,v){try{localStorage.setItem(k,JSON.stringify(v));}catch(e){}}};
var T={will_paste:"将输入到 {arg}",no_autopaste:"电脑当前的窗口不能自动输入，文字会复制到电脑，请在电脑上按 Command+V",
 no_ax:"电脑没有给自由飞辅助功能权限，文字会复制到电脑，请在电脑上按 Command+V",
 busy:"自由飞正在执行任务，等它做完再打字。",off:"电脑上关掉了“打字到电脑”，请在自由飞的设置里打开。",
 pasted:"已输入到 {arg}",copied:"已复制到电脑，请在电脑上按 Command+V",edited:"修改已同步到 {arg}",enter_pressed:"已按回车",
 session_closed:"已结束本段，之后的文字另起一段",expired:"没有可发送的文字，或窗口已切换",closed:"这段文字已结束，修改不会再同步到电脑",
 conflict:"电脑上的文字有变化，已重新同步",interrupted:"电脑切换了窗口，操作已中止",split_text:"文字太长，请分段输入",
 clipboard_busy:"剪贴板忙，请重试",invalid:"请求无效",
 retrying:"连接不稳，正在重连。可以继续说，恢复后会自动送达。",sameWifi:"连不上电脑。请确认手机和电脑在同一个 Wi-Fi，并且电脑上的自由飞开着“手机遥控”。",
 staleBack:"有文字超过 90 秒没能送达，已放回输入框。",enterDropped:"回车没有送达，已取消。",
 r_switched:"已结束 · 窗口已切换",r_window:"已结束 · 窗口已切换",r_entered:"已结束 · 已发送",r_manual:"已结束",r_idle:"已结束 · 超时",
 r_restart:"已结束",r_copied:"仅复制到电脑",r_busy:"已结束 · 自由飞开始执行任务",ended:"已结束",synced:"已与电脑同步",syncing:"同步中",waiting:"待送达"};
var box=$("draft"),sessBox=$("sess"),msg=$("msg");
var mode=LS.get("ffMode","agent")==="type"?"type":"agent";
var autoOn=LS.get("ffAuto",true)!==false,autoDelay=LS.get("ffAutoDelay",800);
if([500,800,1200,2000].indexOf(autoDelay)<0)autoDelay=800;
var ty=null;                         // the Mac's typing state, from the last answer
var live=LS.get("ffLive",null);      // open text {sid,app,text,v,t}: text is what the Mac has
var hist=LS.get("ffHist",[]);        // ended texts, newest first
var Q=LS.get("ffQueue",[]);          // outgoing operations, delivered in order, idempotent by id
var pumping=false,sentEdit=null,forceSync=false;
var composing=false,sessComposing=false,autoTimer=0,editTimer=0,lastInput=0,before="",previous="";
var flash=null,flashTimer=0;
function saveQ(){LS.set("ffQueue",Q);}
function chars(s){return Array.from?Array.from(s).length:s.length;}
function fill(t,arg){return (t||"").replace("{arg}",arg||"");}
function hasOp(a,unsent){for(var i=0;i<Q.length;i++)if(Q[i].a===a&&(!unsent||Q[i].text==null))return true;return false;}

function baseMsg(){
  if(authLost)return["电脑上换过配对码，请重新扫码。","note"];
  if(!up){
    var outage=Date.now()-downSince;
    if(outage>=20000||(!everUp&&outage>=8000))return[T.sameWifi,"note"];
    if(everUp&&outage>=5000)return[T.retrying,""];
    return["",""];
  }
  if(ty&&ty.hint&&T[ty.hint])return[fill(T[ty.hint],ty.front),ty.hint==="will_paste"?"":"note"];
  return["",""];
}
function renderMsg(){
  var m=flash||baseMsg();
  if(msg.textContent!==m[0])msg.textContent=m[0];
  msg.className="msg "+m[1];
}
function say(text,cls,ms){
  flash=[text,cls||""];clearTimeout(flashTimer);flashTimer=setTimeout(function(){flash=null;renderMsg();},ms||5000);renderMsg();
}
function sayCode(r,cls){if(r&&T[r.code])say(fill(T[r.code],r.arg),cls);}

function grow(node){
  if(mode!=="type")return;
  node.style.height="auto";node.style.height=Math.min(node.scrollHeight+2,Math.round(innerHeight*(node===box?.34:.46)))+"px";
}
function setSess(text){
  if(sessBox.value===text)return;
  var focused=document.activeElement===sessBox,a=sessBox.selectionStart,b=sessBox.selectionEnd,atEnd=a===sessBox.value.length;
  sessBox.value=text;
  if(focused){if(atEnd)sessBox.setSelectionRange(text.length,text.length);else sessBox.setSelectionRange(Math.min(a,text.length),Math.min(b,text.length));}
  grow(sessBox);
}
function saveHist(){hist.sort(function(a,b){return (b.t||0)-(a.t||0);});if(hist.length>30)hist.length=30;LS.set("ffHist",hist);}
function histIndex(sid){for(var i=0;i<hist.length;i++)if(hist[i].sid===sid)return i;return -1;}
function mergeHist(list){
  var changed=false;
  list.forEach(function(h){var i=histIndex(h.sid);if(i<0){hist.push(h);changed=true;}else if(hist[i].reason!==h.reason||hist[i].text!==h.text){hist[i]=h;changed=true;}});
  if(changed){saveHist();renderHist();}
}
function endLive(reason){
  if(!live)return;
  if(live.text&&histIndex(live.sid)<0)hist.unshift({sid:live.sid,app:live.app,text:live.text,reason:reason,t:live.t,end:Date.now()});
  live=null;LS.set("ffLive",null);clearTimeout(editTimer);
  Q=Q.filter(function(o){return o.a!=="edit";});saveQ();
  if(document.activeElement===sessBox)sessBox.blur();
  saveHist();renderLive();renderHist();
}
function applyTyping(s){
  ty=s;
  if(s.hist&&s.hist.length)mergeHist(s.hist);
  var ss=s.sess;
  if(!ss){if(live)endLive(live.sid.indexOf(s.boot+"-")===0?"switched":"restart");}
  else if(!live||live.sid!==ss.sid){
    if(live)endLive("switched");
    live={sid:ss.sid,app:ss.app,text:ss.text,v:ss.v,t:ss.t};setSess(ss.text);
  }else if(ss.v!==live.v||forceSync){
    var old=live.text,dirty=sessBox.value!==old;
    live.text=ss.text;live.v=ss.v;
    if(forceSync||!dirty)setSess(ss.text);
    else if(sentEdit&&ss.text===sentEdit.text){/* our own edit landed; keep whatever was typed since */}
    else if(ss.text.indexOf(old)===0)setSess(sessBox.value+ss.text.slice(old.length));   // new text arrived behind an unsent edit
    else setSess(ss.text);
    forceSync=false;
    if(sessBox.value!==live.text)scheduleEdit();
  }
  if(live)LS.set("ffLive",live);
  renderLive();renderMsg();renderSettings();refresh();
}
function renderEmpty(){$("empty").hidden=!!live||hasOp("paste")||hist.length>0;}
function renderLive(){
  $("liveCard").hidden=!live;renderEmpty();
  if(!live)return;
  $("liveApp").textContent=live.app;
  renderSync();grow(sessBox);
}
function renderSync(){
  if(!live)return;
  var dirty=sessBox.value!==live.text||hasOp("edit");
  $("sync").textContent=(dirty?T.syncing:T.synced)+" · "+chars(sessBox.value)+" 字";
}
function clock(t){var d=new Date(t),h=d.getHours(),m=d.getMinutes();return (h<10?"0":"")+h+":"+(m<10?"0":"")+m;}
function make(tag,cls,text){var n=document.createElement(tag);if(cls)n.className=cls;if(text!=null)n.textContent=text;return n;}
function renderHist(){
  $("histSec").hidden=!hist.length;renderEmpty();
  var wrap=$("hist");wrap.textContent="";
  hist.forEach(function(h){
    var card=make("div","card entry ended"),meta=make("div","meta"),foot=make("div","foot");
    meta.appendChild(make("span","badge",T["r_"+h.reason]||T.ended));
    meta.appendChild(make("span","app",(h.app?h.app+" · ":"")+clock(h.t||Date.now())));
    var body=make("div","body",h.text);body.dir="auto";body.onclick=function(){card.classList.toggle("open");};
    var copy=make("button","textbtn","复制");copy.onclick=function(){copyText(h.text);};
    var reuse=make("button","textbtn","放回输入框");
    reuse.onclick=function(){previous=box.value;box.value=box.value?box.value+h.text:h.text;clearTimeout(autoTimer);grow(box);refresh();box.focus();window.scrollTo(0,0);};
    foot.appendChild(copy);foot.appendChild(reuse);card.appendChild(meta);card.appendChild(body);card.appendChild(foot);wrap.appendChild(card);
  });
}
function copyText(text){
  // The page is served over plain HTTP on the LAN, so use the legacy copy path.
  var t=document.createElement("textarea");t.value=text;t.readOnly=true;t.style.cssText="position:fixed;left:-9999px;top:0";
  document.body.appendChild(t);t.select();t.setSelectionRange(0,text.length);
  try{if(document.execCommand("copy"))say("已复制到手机剪贴板","good",2500);}catch(e){}
  document.body.removeChild(t);
}
function renderPending(){
  var list=$("pending"),down=!up&&Date.now()-downSince>900;
  var items=Q.filter(function(o){return o.a==="paste"&&(Date.now()-o.ts>900||down);});
  list.hidden=!items.length;renderEmpty();
  var sig=items.map(function(o){return o.id;}).join();
  if(list.getAttribute("data-sig")===sig)return;
  list.setAttribute("data-sig",sig);list.textContent="";
  items.forEach(function(o){var li=make("li");li.appendChild(make("b","badge queued",T.waiting));li.appendChild(make("span","",o.text));list.appendChild(li);});
}

// ---- Outgoing queue: one operation at a time, a retry repeats the same id ---------
// A text still waiting after a second is shown as waiting, at that moment.
function enqueue(op){op.id=rand();op.ts=Date.now();op.tries=0;Q.push(op);saveQ();renderPending();refresh();pump();
  if(op.a==="paste")setTimeout(renderPending,950);}
function pump(){
  if(pumping)return;
  pumping=true;next();
  function done(){pumping=false;renderPending();renderSync();refresh();}
  function drop(){Q.shift();saveQ();next();}
  function next(){
    if(!Q.length||!up||authLost){done();return;}
    var op=Q[0],age=Date.now()-op.ts;
    // Old text must not pop up on the computer unannounced; an old Enter even less.
    if(op.a==="paste"&&age>90000&&!op.sent){box.value=op.text+box.value;grow(box);say(T.staleBack,"note",9000);drop();return;}
    if(op.a==="enter"&&age>15000){say(T.enterDropped,"note",7000);drop();return;}
    if((op.a==="edit"||op.a==="enter")&&(!live||(op.sid&&op.sid!==live.sid))){if(op.a==="enter")sayCode({code:"expired"},"note");drop();return;}
    var m={action:op.a,id:op.id};
    if(op.a==="paste")m.text=op.text;
    if(op.a==="edit"){
      // Snapshot on first send so a retry repeats exactly the same request.
      if(op.text==null){if(sessComposing){done();return;}op.text=sessBox.value;op.base=live.v;op.sid=live.sid;saveQ();}
      if(op.text===live.text&&op.base===live.v){renderSync();drop();return;}
      m.sid=op.sid;m.base=String(op.base);m.text=op.text;sentEdit=op;
    }
    if(op.a==="enter"){op.sid=live.sid;m.sid=live.sid;}
    op.sent=1;
    call(m,op.a==="edit"?20000:9000).then(function(s){
      var at=Q.indexOf(op);if(at>=0)Q.splice(at,1);saveQ();
      onReply(op,s);
      if(sentEdit===op)sentEdit=null;
      next();
    },function(e){
      if(e.status){
        // The Mac refused the request itself: repeating it cannot help.
        var at=Q.indexOf(op);if(at>=0)Q.splice(at,1);saveQ();
        if(op.a==="paste"){box.value=op.text+box.value;grow(box);}
        say(T.invalid,"note");
      }else{op.tries++;saveQ();}   // retried with the same id after the connection is back
      fail(e);done();
    });
  }
}
function onReply(op,s){
  var r=s.reply||{code:"invalid"};
  if(r.code==="conflict")forceSync=true;
  show(s);
  if(op.a==="paste"){
    if(r.ok)sayCode(r,r.code==="pasted"?"good":"note");
    else{sayCode(r,"note");if(r.code!=="interrupted"){box.value=op.text+box.value;grow(box);}}
  }else if(op.a==="edit"){if(!r.ok)sayCode(r,"note");}
  else sayCode(r,r.ok?"good":"note");
  if(live&&sessBox.value!==live.text)scheduleEdit();
}

// ---- Editing what is already on the computer -------------------------------------
function scheduleEdit(){clearTimeout(editTimer);renderSync();editTimer=setTimeout(flushEdit,300);}
function flushEdit(){
  clearTimeout(editTimer);
  if(!live||sessComposing)return;
  if(sessBox.value===live.text&&!hasOp("edit")){renderSync();return;}
  // One unsent edit is enough: it reads the box when it is sent.
  if(!hasOp("edit",true))enqueue({a:"edit"});
  else pump();
}
sessBox.addEventListener("input",function(){grow(sessBox);scheduleEdit();});
sessBox.addEventListener("compositionstart",function(){sessComposing=true;clearTimeout(editTimer);});
sessBox.addEventListener("compositionend",function(){sessComposing=false;scheduleEdit();});
sessBox.addEventListener("blur",function(){if(live&&sessBox.value!==live.text)flushEdit();});

// ---- Composer --------------------------------------------------------------------
function refresh(){
  $("count").textContent=chars(box.value)+" 字";
  $("paste").disabled=authLost||!box.value.trim();
  $("enter").disabled=authLost||!(live||box.value.trim()||hasOp("paste"));
  $("undo").disabled=box.value===previous;
  $("clear").disabled=!box.value;
}
function sendDraft(){
  var text=box.value;
  if(!text.trim()||authLost)return false;
  if(utf8(text).length>48000){say(T.split_text,"note");return false;}
  if(live&&sessBox.value!==live.text)flushEdit();
  previous=text;box.value="";before="";grow(box);
  enqueue({a:"paste",text:text});
  return true;
}
function autoSchedule(){
  clearTimeout(autoTimer);
  if(!autoOn||composing||!box.value.trim())return;
  autoTimer=setTimeout(function(){if(autoOn&&!composing&&mode==="type"&&box.value.trim())sendDraft();},autoDelay);
}
box.addEventListener("beforeinput",function(){before=box.value;});
box.addEventListener("input",function(){lastInput=Date.now();previous=before;grow(box);refresh();autoSchedule();});
box.addEventListener("compositionstart",function(){composing=true;clearTimeout(autoTimer);});
box.addEventListener("compositionend",function(){composing=false;autoSchedule();});
function change(text){var was=box.value;box.value=text;previous=was;clearTimeout(autoTimer);grow(box);box.focus();refresh();}
$("undo").onclick=function(){change(previous);};
$("clear").onclick=function(){change("");};
$("newline").onclick=function(){previous=box.value;var a=box.selectionStart,b=box.selectionEnd;box.value=box.value.slice(0,a)+"\n"+box.value.slice(b);box.setSelectionRange(a+1,a+1);grow(box);box.focus();refresh();autoSchedule();};
$("paste").onclick=function(){clearTimeout(autoTimer);sendDraft();};
$("enter").onclick=function(){clearTimeout(autoTimer);sendDraft();if(live&&sessBox.value!==live.text)flushEdit();enqueue({a:"enter"});};
$("endSession").onclick=function(){if(live&&sessBox.value!==live.text)flushEdit();enqueue({a:"new"});};
$("clearHist").onclick=function(){hist=[];saveHist();renderHist();};
// Keep the keyboard open when a button is tapped.
$("typeView").addEventListener("mousedown",function(e){var n=e.target;while(n&&n!==this){if(n.tagName==="BUTTON"){e.preventDefault();return;}n=n.parentNode;}});

// ---- Settings and the mode switch --------------------------------------------------
function renderSettings(){
  $("autoSwitch").setAttribute("aria-checked",autoOn?"true":"false");
  $("delayItem").hidden=!autoOn;
  var seg=$("delaySeg").children;for(var i=0;i<seg.length;i++)seg[i].className=+seg[i].getAttribute("data-ms")===autoDelay?"on":"";
  $("clipSwitch").setAttribute("aria-checked",!ty||ty.clip!==false?"true":"false");$("clipSwitch").disabled=!up;
}
$("autoSwitch").onclick=function(){autoOn=!autoOn;LS.set("ffAuto",autoOn);if(autoOn)autoSchedule();else clearTimeout(autoTimer);renderSettings();};
$("delaySeg").onclick=function(e){var ms=+e.target.getAttribute("data-ms");if(!ms)return;autoDelay=ms;LS.set("ffAutoDelay",ms);renderSettings();};
// Clipboard restore is a setting of the computer, so it is changed there and read back from its state.
$("clipSwitch").onclick=function(){var want=!(ty&&ty.clip!==false);call({action:"set",restoreClipboard:want?"yes":"no"}).then(show,fail);};
$("reconnect").onclick=function(){wake();};
function setMode(m){
  mode=m;LS.set("ffMode",m);
  document.body.classList.toggle("typing",m==="type");
  $("agentView").hidden=m==="type";$("typeView").hidden=m!=="type";
  var b=$("modeSeg").children;for(var i=0;i<b.length;i++)b[i].classList.toggle("on",b[i].getAttribute("data-mode")===m);
  if(m!=="type")clearTimeout(autoTimer);
  if(lastStatus)$("modeSeg").children[0].classList.toggle("alert",!!lastStatus.confirm&&m==="type");
  grow(box);renderLive();renderConn();renderMsg();refresh();
  clearTimeout(pollTimer);poll();
}
$("modeSeg").onclick=function(e){var m=e.target.getAttribute("data-mode");if(m&&m!==mode)setMode(m);};
setInterval(function(){renderConn();renderMsg();renderPending();if(up&&Q.length)pump();},1000);

if(live)sessBox.value=live.text;
renderHist();renderSettings();
setMode(mode);
})();
</script>
</body>
</html>
"""#
}
