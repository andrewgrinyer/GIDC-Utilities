// Draws a UPC-A / EAN-13 bar code as a 1280x720 PGM, for tests/hwscan.js.
//   node tests/hwscan-barcode.js 036000291452 out.pgm
const fs=require('fs');
const L=['0001101','0011001','0010011','0111101','0100011','0110001','0101111','0111011','0110111','0001011'];
const G=L.map(s=>s.split('').map(c=>c==='0'?'1':'0').reverse().join(''));
const R=L.map(s=>s.split('').map(c=>c==='0'?'1':'0').join(''));
const P=['LLLLLL','LLGLGG','LLGGLG','LLGGGL','LGLLGG','LGGLLG','LGGGLL','LGLGLG','LGLGGL','LGGLGL'];
let d=process.argv[2]; if(d.length===12) d='0'+d;
let bits='101'; const p=P[+d[0]];
for(let i=1;i<7;i++) bits+=(p[i-1]==='L'?L:G)[+d[i]];
bits+='01010'; for(let i=7;i<13;i++) bits+=R[+d[i]]; bits+='101';
const W=1280,H=720,mod=6,w=bits.length*mod, ox=(W-w)/2|0, img=Buffer.alloc(W*H,255);
for(let y=260;y<460;y++) for(let i=0;i<bits.length;i++) if(bits[i]==='1') for(let k=0;k<mod;k++) img[y*W+ox+i*mod+k]=0;
fs.writeFileSync(process.argv[3], Buffer.concat([Buffer.from(`P5 ${W} ${H} 255\n`), img]));
