import Foundation

enum RemotePage {
    /// Served at /?t=<token>. Big touch targets so it works from inside the headset browser.
    /// Text follows the app's UI language (same as the status strings the API returns):
    /// `⟦中文⟧` in the template → `tr` lookup (HTML-escaped); JS strings come from the `L` table.
    static var html: String {
        var out = template.replacingOccurrences(of: "⟦lang⟧", with: L10n.isEnglish ? "en" : "zh")
        let js: [String: String] = [
            "offline": L10n.lookup("连不上 Mac 上的 WideQuest"), "noDevice": L10n.lookup("头显未连接"),
            "flat": L10n.lookup("平面"), "stereo": L10n.lookup("3D 左右眼"), "wide": L10n.lookup("标准"),
            "ultra": L10n.lookup("超广角"), "left": L10n.lookup("左眼"), "right": L10n.lookup("右眼"),
            "download": L10n.lookup("下载"), "native": L10n.lookup("原生"),
        ]
        let json = (try? JSONSerialization.data(withJSONObject: js)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        out = out.replacingOccurrences(of: "⟦L⟧", with: json)
        // static HTML text
        while let r = out.range(of: "⟦"), let e = out.range(of: "⟧", range: r.upperBound..<out.endIndex) {
            let key = String(out[r.upperBound..<e.lowerBound])
            let text = L10n.lookup(key).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            out.replaceSubrange(r.lowerBound..<e.upperBound, with: text)
        }
        return out
    }

    private static let template = #"""
<!doctype html><html lang="⟦lang⟧"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="color-scheme" content="light dark">
<title>⟦WideQuest 遥控⟧</title><style>
:root{--bg:#f2f2f7;--card:#fff;--text:#1c1c1e;--sub:#8e8e93;--seg:#e3e3e8;--on:#fff;--accent:#0a84ff;--red:#ff3b30}
@media (prefers-color-scheme:dark){:root{--bg:#000;--card:#1c1c1e;--text:#f2f2f7;--sub:#8e8e93;--seg:#2c2c2e;--on:#636366}}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body{font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC",system-ui,sans-serif;background:var(--bg);color:var(--text);margin:0;padding:24px 18px 40px}
.wrap{max-width:640px;margin:0 auto}
header{display:flex;align-items:center;justify-content:space-between;margin-bottom:18px}
h1{font-size:28px;font-weight:700;margin:0;letter-spacing:-.3px}
.dev{font-size:14px;color:var(--sub);display:flex;align-items:center;gap:6px}.dev i{width:8px;height:8px;border-radius:50%;background:#34c759;display:inline-block}.dev.off i{background:#ff9500}
.card{background:var(--card);border-radius:18px;padding:18px;margin-bottom:16px}
.label{font-size:13px;color:var(--sub);margin:0 0 8px 4px;font-weight:600}
.seg{display:flex;background:var(--seg);border-radius:12px;padding:3px;gap:2px;margin-bottom:14px}
.seg button{flex:1;border:0;background:transparent;color:var(--text);font-size:17px;font-weight:600;padding:12px 4px;border-radius:10px;cursor:pointer}
.seg button.on{background:var(--on);box-shadow:0 1px 4px rgba(0,0,0,.15)}
.seg button:disabled{opacity:.4}
.summary{font-size:14px;color:var(--sub);text-align:center;font-variant-numeric:tabular-nums}
.rec{display:flex;flex-direction:column;align-items:center;padding:26px 18px}
#timer{font-size:56px;font-weight:300;font-variant-numeric:tabular-nums;letter-spacing:1px;margin-bottom:18px;color:var(--sub)}
#timer.live{color:var(--red)}
#shutter{width:112px;height:112px;border-radius:50%;border:6px solid var(--seg);background:transparent;display:flex;align-items:center;justify-content:center;cursor:pointer;padding:0}
#shutter span{display:block;width:86px;height:86px;border-radius:43px;background:var(--red);transition:all .3s cubic-bezier(.3,1.4,.5,1)}
#shutter.live span{width:40px;height:40px;border-radius:9px}
#shutter:disabled{opacity:.4}
#status{font-size:15px;color:var(--sub);margin-top:16px;text-align:center;min-height:20px}
.tip{font-size:13px;color:var(--sub);text-align:center;margin:-4px 0 18px}
#files{display:grid;grid-template-columns:repeat(auto-fill,minmax(180px,1fr));gap:12px}
.f{background:var(--card);border-radius:14px;overflow:hidden}.f video{width:100%;aspect-ratio:16/10;background:#000;display:block;object-fit:contain}
.f .m{padding:8px 10px 10px;font-size:12px;color:var(--sub)}.f .m b{display:block;color:var(--text);font-size:13px;margin-bottom:2px;font-weight:600}
.f a{color:var(--accent);text-decoration:none;font-weight:600}
</style></head><body><div class="wrap">
<header><h1>WideQuest</h1><div class="dev off" id="dev"><i></i><span>…</span></div></header>
<div class="label">⟦画幅⟧</div><div class="seg" id="aspects"></div>
<div class="label">⟦类型⟧</div><div class="seg" id="stereo"></div>
<div class="label">⟦视野⟧</div><div class="seg" id="framing"></div>
<div class="label">⟦眼睛⟧</div><div class="seg" id="eye"></div>
<div class="summary" id="summary"></div>
<div class="card rec" style="margin-top:16px">
 <div id="timer">00:00</div>
 <button id="shutter" onclick="toggle()"><span></span></button>
 <div id="status">…</div>
</div>
<div class="tip">⟦在头显里点了开始后，把浏览器窗口挪开或关小，不然它也会被录进去。⟧</div>
<div class="label">⟦最近的录像⟧</div><div id="files"></div>
</div><script>
const T=new URLSearchParams(location.search).get('t');let s={};const L=⟦L⟧;
const api=(p,m)=>fetch(p+(p.includes('?')?'&':'?')+'t='+T,{method:m||'GET'});
async function toggle(){await api('/api/'+(s.recording?'stop':'start'),'POST');setTimeout(poll,300)}
async function set(k,v){await api('/api/set?'+k+'='+encodeURIComponent(v),'POST');poll()}
const fmt=t=>{t=Math.max(0,Math.floor(t));return String(Math.floor(t/60)).padStart(2,'0')+':'+String(t%60).padStart(2,'0')};
const esc=x=>String(x).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const seg=(items,cur,key,lock)=>items.map(([k,l])=>'<button class="'+(k==cur?'on':'')+'" '+(lock?'disabled':'')+' onclick="set(\''+key+'\',\''+k+'\')">'+esc(l)+'</button>').join('');
async function poll(){try{s=await (await api('/api/status')).json()}catch(e){document.getElementById('status').textContent=L.offline;return}
 const lock=s.recording||s.busy, d=document.getElementById('dev');
 d.className='dev'+(s.connected?'':' off');d.querySelector('span').textContent=s.connected?(s.device.split('·')[0]+(s.battery!=null?' · '+s.battery+'%':'')):L.noDevice;
 const sh=document.getElementById('shutter');sh.className=s.recording?'live':'';sh.disabled=s.busy||(!s.connected&&!s.recording);
 document.getElementById('status').textContent=s.msg;
 document.getElementById('summary').textContent=s.summary;
 document.getElementById('aspects').innerHTML=seg(s.aspects.map(a=>[a.id,a.id=='native'?L.native:a.id]),s.aspect,'aspect',lock);
 document.getElementById('stereo').innerHTML=seg([['0',L.flat],['1',L.stereo]],s.stereo?'1':'0','stereo',lock);
 document.getElementById('framing').innerHTML=seg([['wide',L.wide],['ultra',L.ultra]],s.stereo?'wide':s.framing,'framing',lock||s.stereo);
 document.getElementById('eye').innerHTML=seg([['left',L.left],['right',L.right]],s.eye,'eye',lock||s.stereo);
 const names=s.files.map(f=>f.name+f.info).join('|');
 if(names!==window._n){window._n=names;
  document.getElementById('files').innerHTML=s.files.slice(0,12).map(f=>{const u='/files/'+encodeURIComponent(f.name)+'?t='+T;
   return '<div class="f"><video src="'+u+'#t=0.5" preload="metadata" controls playsinline></video><div class="m"><b>'+esc(f.info.split(' · ').slice(0,2).join(' · ')||f.name)+'</b>'+f.mb+' MB · <a href="'+u+'&dl=1" download>'+esc(L.download)+'</a></div></div>'}).join('')}
 tick()}
function tick(){const t=document.getElementById('timer');t.textContent=s.recording&&s.since?fmt(Date.now()/1000-s.since):'00:00';t.className=s.recording?'live':''}
poll();setInterval(poll,2000);setInterval(tick,500);
</script></body></html>
"""#
}
