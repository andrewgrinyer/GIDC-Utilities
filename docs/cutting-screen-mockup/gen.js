require('./drawings.js'); const D = globalThis.GidcDrawings; const fs=require('fs');
const base={project:'NEWman 4235',job:'5046',cutDate:'Thu 18 Dec 2026'};
fs.writeFileSync('bifold-single.svg', D.bifold({...base, doorName:'3 (BiFold, single)', location:'Bed 2 - Closet', blank:'1 x 30 x 80', banner:'SINGLE BIFOLD  ·  HOLLOW CORE 1 3/8"  ·  CAPE COD', panels:2, blankW:30, finishedW:29.25, height:79, pins:['A']}));
fs.writeFileSync('bifold-double.svg', D.bifold({...base, doorName:'4 (BiFold, double)', location:'Master Closet', blank:'2 x 36 x 80', banner:'DOUBLE BIFOLD  ·  HOLLOW CORE 1 3/8"  ·  CAPE COD  ·  RE-STILE', panels:4, blankW:72, finishedW:68, height:79, pins:['A','D']}));
fs.writeFileSync('bypass-2.svg', D.bypass({...base, doorName:'5 (ByPass, 2 doors)', location:'Bed 1 - Closet', blank:'2 x 30 x 80', banner:'BYPASS 2 DOORS  ·  HOLLOW CORE 1 3/8"  ·  CAPE COD  ·  FINGER PULL ROUND', doors:2, panelW:30, height:78.5, finger:'Round'}));
fs.writeFileSync('bypass-3.svg', D.bypass({...base, doorName:'6 (ByPass, 3 doors)', location:'Basement - Closet', blank:'3 x 36 x 80', banner:'BYPASS 3 DOORS  ·  SOLID CORE 1 3/8"  ·  CAPE COD  ·  FINGER PULL SQUARE', doors:3, panelW:36, height:78.5, finger:'Square'}));
fs.writeFileSync('pivot.svg', D.pivot({...base, doorName:'7 (Single Pivot)', location:'Office', blank:'1 x 36 x 96', banner:'SINGLE PIVOT  ·  SOLID CORE 1 3/8"  ·  15 LITE CLEAR', doors:1, panelW:35.375, height:93.5}));
console.log(D.astragalNote(0), D.astragalNote(0.375), D.bifoldCuts(2,30,29.25), D.bifoldCuts(4,72,68).cuts[0]);
