const {app,BrowserWindow,session,ipcMain,clipboard,shell}=require("electron");
// 線上更新：公開下載區只放 update.json 與 Release 安裝檔，不放原始碼。
// update.json 格式：{"version":"1.5.0","notes":"更新說明","windows":{"url":"https://github.com/rong0912236207-stack/stardream-downloads/releases/download/v1.5.0/StarDreamCabin-v1.5.0.exe"},"mac":{"url":"https://github.com/rong0912236207-stack/stardream-downloads/releases/download/v1.5.0/StarDreamCabin-v1.5.0.dmg"}}
const UPDATE_JSON_URL="https://raw.githubusercontent.com/rong0912236207-stack/stardream-downloads/main/update.json";
const path=require("path"),fs=require("fs"),os=require("os"),crypto=require("crypto");
const {execFileSync,spawn}=require("child_process");
// 授權密鑰（分段編碼，僅作阻擋用途，非不可破解）
const _p=__LICENSE_PARTS__;
function _secret(){return _p.map(s=>Buffer.from(s,"base64").toString().split("").reverse().join("")).join("");}
function group(s){return s.match(/.{1,4}/g).join("-");}
function normCode(s){return String(s||"").toUpperCase().replace(/[^A-Z0-9]/g,"");}
function machineRaw(){
  if(process.platform==="win32"){
    try{
      const out=execFileSync("reg",["query","HKLM\\SOFTWARE\\Microsoft\\Cryptography","/v","MachineGuid"],{encoding:"utf8",windowsHide:true,timeout:5000});
      const m=out.match(/MachineGuid\s+REG_SZ\s+([0-9a-fA-F-]{36})/);
      if(m)return "guid:"+m[1].toLowerCase();
    }catch(e){}
  }
  if(process.platform==="darwin"){
    try{
      const out=execFileSync("/usr/sbin/ioreg",["-rd1","-c","IOPlatformExpertDevice"],{encoding:"utf8",timeout:5000});
      const m=out.match(/"IOPlatformUUID"\s*=\s*"([0-9a-fA-F-]{36})"/);
      if(m)return "guid:"+m[1].toLowerCase();
    }catch(e){}
  }
  let mac="";
  try{const ifs=os.networkInterfaces();for(const k in ifs)for(const i of ifs[k])if(!i.internal&&i.mac&&i.mac!=="00:00:00:00:00:00"){mac=i.mac;break;}}catch(e){}
  let user="";try{user=os.userInfo().username;}catch(e){}
  return "fallback:"+os.hostname()+"|"+user+"|"+mac;
}
let _mc=null;
function machineCode(){
  if(_mc)return _mc;
  const h=crypto.createHash("sha256").update("stardream-machine:"+machineRaw()).digest("hex").toUpperCase();
  _mc=group(h.slice(0,12));return _mc;
}
function activationFor(mc){
  const h=crypto.createHmac("sha256",_secret()).update("stardream-activate:"+normCode(mc)).digest("hex").toUpperCase();
  return group(h.slice(0,16));
}
function licensePath(){return path.join(app.getPath("userData"),"license.json");}
function isActivated(){
  try{
    const j=JSON.parse(fs.readFileSync(licensePath(),"utf8"));
    return normCode(j.machineCode)===normCode(machineCode())&&normCode(j.code)===normCode(activationFor(machineCode()));
  }catch(e){return false;}
}
ipcMain.handle("license-status",()=>({machineCode:machineCode(),activated:isActivated()}));
ipcMain.handle("license-activate",(e,code)=>{
  if(normCode(code)!==normCode(activationFor(machineCode())))return {ok:false,error:"啟動碼不正確，請確認後再試一次。"};
  try{fs.mkdirSync(path.dirname(licensePath()),{recursive:true});
    fs.writeFileSync(licensePath(),JSON.stringify({machineCode:machineCode(),code:group(normCode(code)),activatedAt:new Date().toISOString()}),"utf8");
  }catch(err){return {ok:false,error:"儲存授權失敗："+err.message};}
  return {ok:true};
});
ipcMain.handle("copy-text",(e,text)=>{clipboard.writeText(String(text||""));return true;});
function cmpVer(a,b){
  const pa=String(a||"").replace(/^v/i,"").split(".").map(n=>parseInt(n,10)||0);
  const pb=String(b||"").replace(/^v/i,"").split(".").map(n=>parseInt(n,10)||0);
  for(let i=0;i<Math.max(pa.length,pb.length);i++){
    const d=(pa[i]||0)-(pb[i]||0);
    if(d)return d>0?1:-1;
  }
  return 0;
}
async function fetchUpdateInfo(){
  const ctl=new AbortController();
  const timer=setTimeout(()=>ctl.abort(),8000);
  try{
    const r=await fetch(UPDATE_JSON_URL,{signal:ctl.signal,cache:"no-store",headers:{"Cache-Control":"no-cache"}});
    if(!r.ok)throw new Error("update.json HTTP "+r.status);
    const j=await r.json();
    const plat=process.platform==="darwin"?"mac":"windows";
    const url=String((j[plat]&&j[plat].url)||(plat==="mac"?j.macUrl:j.winUrl)||"");
    const validUrl=/^https:\/\/github\.com\/rong0912236207-stack\/stardream-downloads\/releases\/download\//.test(url);
    return {version:String(j.version||""),notes:String(j.notes||""),url:validUrl?url:""};
  }finally{clearTimeout(timer);}
}
ipcMain.handle("check-update",async()=>{
  try{
    const j=await fetchUpdateInfo();
    const hasUpdate=cmpVer(j.version,app.getVersion())>0&&!!j.url;
    return {ok:true,hasUpdate,current:app.getVersion(),latest:j.version,notes:j.notes,url:hasUpdate?j.url:"",platform:process.platform};
  }catch(e){return {ok:false,hasUpdate:false,current:app.getVersion(),platform:process.platform};}
});
let _updating=false;
async function downloadFile(url,dest,onProgress){
  const r=await fetch(url,{cache:"no-store",redirect:"follow"});
  if(!r.ok||!r.body)throw new Error("下載失敗 HTTP "+r.status);
  const total=Number(r.headers.get("content-length")||0);
  let done=0,last=0;
  const out=fs.createWriteStream(dest);
  try{
    for await(const chunk of r.body){
      done+=chunk.length;
      if(!out.write(chunk))await new Promise(res=>out.once("drain",res));
      const pct=total?Math.floor(done*100/total):0;
      if(pct!==last||done===total){last=pct;onProgress({stage:"downloading",percent:pct,downloaded:done,total});}
    }
    await new Promise((res,rej)=>{out.end(res);out.on("error",rej);});
  }catch(e){out.destroy();try{fs.unlinkSync(dest);}catch(_){}throw e;}
  return done;
}
// 更新助手模式：新版 exe 帶 --stardream-update 啟動時不開視窗，
 // 等主程序結束後覆蓋舊 exe 並重開。完全不用 cmd/ps1/vbs，不跳黑視窗。
const _updIdx=process.argv.indexOf("--stardream-update");
const IS_UPDATE_HELPER=_updIdx>=0;
function updLog(m){try{fs.appendFileSync(path.join(os.tmpdir(),"stardream-update.log"),new Date().toISOString()+" "+m+"\r\n");}catch(_){}}
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
async function runUpdateHelper(){
  const newExe=process.argv[_updIdx+1],target=process.argv[_updIdx+2],pid=parseInt(process.argv[_updIdx+3],10);
  const old=target+".old";
  updLog("helper start new="+newExe+" target="+target+" pid="+pid);
  try{
    for(let i=0;i<60;i++){try{process.kill(pid,0);}catch(_){break;}await sleep(500);}
    await sleep(500);
    try{fs.unlinkSync(old);}catch(_){}
    let renamed=false;
    for(let i=0;i<30&&!renamed;i++){try{fs.renameSync(target,old);renamed=true;}catch(e){updLog("rename retry "+e.message);await sleep(500);}}
    if(!renamed)throw new Error("rename target failed");
    fs.copyFileSync(newExe,target);
    updLog("copy ok, starting new version");
    spawn(target,[],{detached:true,stdio:"ignore",windowsHide:false}).unref();
    setTimeout(()=>{try{fs.unlinkSync(old);}catch(_){}try{fs.unlinkSync(newExe);}catch(_){}},3000);
    await sleep(3500);
  }catch(err){
    updLog("helper failed: "+(err&&err.message||err)+", rollback");
    try{if(fs.existsSync(old)){try{fs.unlinkSync(target);}catch(_){}fs.renameSync(old,target);}}catch(_){}
    try{spawn(target,[],{detached:true,stdio:"ignore"}).unref();}catch(_){}
    await sleep(1000);
  }
  app.exit(0);
}
ipcMain.handle("install-update",async(e)=>{
  if(_updating)return {ok:false,error:"更新進行中，請稍等一下，不要重複按。"};
  _updating=true;
  const send=p=>{try{e.sender.send("update-progress",p);}catch(_){}};
  try{
    const j=await fetchUpdateInfo();
    if(!(cmpVer(j.version,app.getVersion())>0)||!j.url)throw new Error("目前已是最新版。");
    if(process.platform==="darwin"){
      const dest=path.join(app.getPath("downloads"),"StarDreamCabin-v"+j.version+".dmg");
      send({stage:"downloading",percent:0});
      await downloadFile(j.url,dest,send);
      if(fs.statSync(dest).size<1000000)throw new Error("下載檔案不完整，請再試一次。");
      send({stage:"downloaded",percent:100});
      const err=await shell.openPath(dest);
      if(err)await shell.openExternal(j.url);
      return {ok:true,platform:"darwin",version:j.version,path:dest,message:"新版已下載並開啟，請把 App 拖進 Applications 覆蓋舊版。"};
    }
    if(process.platform!=="win32")throw new Error("此系統不支援自動更新。");
    const target=process.env.PORTABLE_EXECUTABLE_FILE||process.execPath;
    const dest=path.join(os.tmpdir(),"stardream-update-v"+j.version+".exe");
    send({stage:"downloading",percent:0});
    await downloadFile(j.url,dest,send);
    const fd=fs.openSync(dest,"r");const magic=Buffer.alloc(2);fs.readSync(fd,magic,0,2,0);fs.closeSync(fd);
    if(fs.statSync(dest).size<1000000||magic.toString()!=="MZ")throw new Error("下載檔案不完整，請再試一次。");
    updLog("downloaded v"+j.version+", spawning new exe as update helper");
    const child=spawn(dest,["--stardream-update",dest,target,String(process.pid)],{detached:true,stdio:"ignore",windowsHide:true});
    child.unref();
    send({stage:"restarting",percent:100});
    setTimeout(()=>app.quit(),800);
    return {ok:true,platform:"win32",version:j.version,message:"下載完成，程式將自動關閉、覆蓋並重新開啟。"};
  }catch(err){
    _updating=false;
    send({stage:"error",error:String(err&&err.message||err)});
    return {ok:false,error:String(err&&err.message||err)};
  }
});
ipcMain.handle("open-external",async(e,url)=>{
  if(!/^https:\/\//.test(String(url||"")))return false;
  await shell.openExternal(String(url));
  return true;
});
// 攻略 webview 外連（KKday/JOYTEL/蝦皮聯盟等 target=_blank）：攻略站內連結留在 webview，
// 外部 http/https 連結改用系統瀏覽器開啟。官方登入 webview 不受影響（只攔目前在攻略站的 guest）。
const GUIDE_HOST="rong0912236207-stack.github.io";
function hostOf(u){try{return new URL(String(u||"")).hostname;}catch(e){return "";}}
function isHttpUrl(u){return /^https?:\/\//i.test(String(u||""));}
app.on("web-contents-created",(event,contents)=>{
  if(contents.getType()!=="webview")return;
  contents.setWindowOpenHandler(({url})=>{
    if(hostOf(contents.getURL())!==GUIDE_HOST)return {action:"allow"};
    if(hostOf(url)===GUIDE_HOST){contents.loadURL(url);return {action:"deny"};}
    if(isHttpUrl(url))shell.openExternal(url);
    return {action:"deny"};
  });
  contents.on("will-navigate",(e,url)=>{
    if(hostOf(contents.getURL())!==GUIDE_HOST)return;
    if(hostOf(url)===GUIDE_HOST||!isHttpUrl(url))return;
    e.preventDefault();shell.openExternal(url);
  });
});
function createWindow(){const win=new BrowserWindow({width:1200,height:850,title:"小新郵輪助手",icon:path.join(__dirname,"icon.png"),backgroundColor:"#fff6e8",
 webPreferences:{preload:path.join(__dirname,"preload.js"),contextIsolation:true,nodeIntegration:false,webviewTag:true}});
 win.setMenuBarVisibility(false);win.loadFile(path.join(__dirname,"index.html"));}
ipcMain.handle("logout",async()=>{await session.fromPartition("persist:stardream").clearStorageData();return true;});
app.whenReady().then(()=>{if(IS_UPDATE_HELPER){runUpdateHelper();return;}createWindow();
  // 更新後清掉舊版 .old（更新當下可能被鎖定刪不掉）
  if(process.platform==="win32"){const t=process.env.PORTABLE_EXECUTABLE_FILE||process.execPath;
    setTimeout(()=>{try{fs.unlinkSync(t+".old");}catch(_){}},5000);}
});
app.on("window-all-closed",()=>{if(process.platform!=="darwin")app.quit();});
