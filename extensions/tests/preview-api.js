// Development-only browser API adapter. Not included in extension packages.
const listeners=[];
window.chrome={
 storage:{local:{async get(key){const raw=localStorage.getItem('buckets-preview-'+key);return raw===null?{}:{[key]:JSON.parse(raw)}},async set(values){for(const [key,value]of Object.entries(values)){localStorage.setItem('buckets-preview-'+key,JSON.stringify(value));listeners.forEach(fn=>fn({[key]:{newValue:value}},'local'));}}},onChanged:{addListener(fn){listeners.push(fn)}}},
 tabs:{async query(){return[{url:'https://developer.apple.com/safari/',title:'Safari for developers'}]},async create({url}){window.open(url,'_blank')}},
 runtime:{getURL(path){return path},async openOptionsPage(){location.href='library.html'}}
};
