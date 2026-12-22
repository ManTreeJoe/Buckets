import {cp,mkdir,readFile,writeFile,rm,access} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import path from 'node:path';
const root=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
for(const browser of ['chrome','firefox','safari']){
 const out=path.join(root,'dist',browser);await rm(out,{recursive:true,force:true});await mkdir(out,{recursive:true});await cp(path.join(root,'src'),out,{recursive:true});
 const manifest=JSON.parse(await readFile(path.join(out,'manifest.json'),'utf8'));
 if(browser==='firefox')manifest.browser_specific_settings={gecko:{id:'buckets@nathanbupte.com',strict_min_version:'140.0',data_collection_permissions:{required:['none']}},gecko_android:{strict_min_version:'142.0'}};
 if(browser==='safari'){delete manifest.minimum_chrome_version;delete manifest.options_ui.open_in_tab;}
 await writeFile(path.join(out,'manifest.json'),JSON.stringify(manifest,null,2)+'\n');
}
try{const resources=path.join(root,'safari/Buckets Browser/Shared (Extension)/Resources');await access(resources);await cp(path.join(root,'dist/safari'),resources,{recursive:true});}catch(error){if(error.code!=='ENOENT')throw error;}
console.log('Built Chrome, Firefox, and Safari extension sources.');
