import {readFile,stat} from 'node:fs/promises';
import {join} from 'node:path';

function inspect(bytes){
  const u16=offset=>bytes.readUInt16LE(offset),u32=offset=>bytes.readUInt32LE(offset);
  if(u16(0)!==0x5a4d)throw new Error('Not a Windows PE file');
  const pe=u32(0x3c);
  if(u32(pe)!==0x4550)throw new Error('Invalid PE header');
  const machine=u16(pe+4),sections=u16(pe+6),optional=pe+24;
  if(u16(optional)!==0x20b)throw new Error('Expected PE32+');
  const sectionStart=optional+u16(pe+20);
  const map=rva=>{
    for(let i=0;i<sections;i++){
      const s=sectionStart+i*40,base=u32(s+12),length=Math.max(u32(s+8),u32(s+16));
      if(rva>=base&&rva<base+length)return u32(s+20)+rva-base;
    }
    throw new Error('RVA not mapped: '+rva.toString(16));
  };
  const cstr=offset=>{const end=bytes.indexOf(0,offset);if(end<0)throw new Error('Unterminated PE string');return bytes.toString('ascii',offset,end);};
  const exports=[];
  const exportRva=u32(optional+112);
  if(exportRva){
    const table=map(exportRva),count=u32(table+24),names=map(u32(table+32));
    for(let i=0;i<count;i++)exports.push(cstr(map(u32(names+i*4))));
  }
  const imports=[];
  const importRva=u32(optional+120);
  if(importRva){
    const table=map(importRva);
    for(let i=0;i<512;i++){
      const descriptor=table+i*20,name=u32(descriptor+12);
      if(!name)break;
      imports.push(cstr(map(name)));
    }
  }
  return {machine,exports,imports};
}
const dir=process.argv[2];
if(!dir)throw new Error('Usage: node installer/check-package.mjs <plugin-folder>');
for(const file of ['stream-notify.dll','Qt6WebSockets.dll','data/qt-plugins/tls/qschannelbackend.dll']){
  await stat(join(dir,file));
}
const plugin=inspect(await readFile(join(dir,'stream-notify.dll')));
if(plugin.machine!==0x8664)throw new Error('Notify DLL is not AMD64');
const requiredExports=['obs_module_load','obs_module_unload','obs_module_ver','obs_module_set_pointer','obs_module_name'];
for(const name of requiredExports)if(!plugin.exports.includes(name))throw new Error('Missing OBS export: '+name);
const imports=new Set(plugin.imports.map(name=>name.toLowerCase()));
for(const name of ['obs.dll','obs-frontend-api.dll','qt6core.dll','qt6gui.dll','qt6widgets.dll','qt6network.dll','qt6websockets.dll'])
  if(!imports.has(name))throw new Error('Missing expected dependency: '+name);
for(const name of ['Qt6WebSockets.dll','data/qt-plugins/tls/qschannelbackend.dll']){
  if(inspect(await readFile(join(dir,name))).machine!==0x8664)throw new Error(name+' is not AMD64');
}
console.log(JSON.stringify({machine:'AMD64',exports:requiredExports,imports:plugin.imports},null,2));
