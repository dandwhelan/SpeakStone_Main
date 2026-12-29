// node render.js <video> [stills t1,t2,...]
const {chromium}=require('playwright'),{spawn,execSync}=require('child_process'),fs=require('fs');
const v=process.argv[2],still=process.argv[3],FPS=30,N=4,D=__dirname;
(async()=>{const b=await chromium.launch({args:['--allow-file-access-from-files']});
 const mk=async()=>{let p=await b.newPage({viewport:v=='trailer'?{width:1920,height:1080}:{width:1080,height:1920}});p.on('pageerror',e=>console.log('ERR',e.message));await p.goto('file://'+D+'/page.html?v='+v);await p.evaluate(async()=>{await document.fonts.ready;await Promise.all([...document.images].map(i=>i.decode()))});return p};
 if(still){let p=await mk();for(const t of still.split(',')){await p.evaluate(t=>seek(t),+t);await p.waitForTimeout(150);await p.screenshot({path:`${D}/out/${v}_${t}.jpg`,type:'jpeg',quality:80})}return b.close()}
 let ps=await Promise.all([...Array(N)].map(mk)),tot=Math.round(await ps[0].evaluate(()=>TOTAL)*FPS),dir=D+'/frames_'+v;fs.rmSync(dir,{recursive:true,force:true});fs.mkdirSync(dir);
 await Promise.all(ps.map(async(p,i)=>{for(let f=i;f<tot;f+=N){await p.evaluate(t=>{seek(t)},f/FPS);await p.screenshot({path:`${dir}/${String(f).padStart(5,'0')}.jpg`,type:'jpeg',quality:95})}}));
 await b.close();console.log(v,tot,'frames')})();
