// Same mass curve and damped pendulum used by the iPhone app.
export function parameters(id, count) {
  let seed=2166136261;for(const c of id.toUpperCase())seed=Math.imul(seed^c.charCodeAt(0),16777619)>>>0;
  const links=Math.min(200,Math.max(0,count));
  const mass=1+links*.02+3*(1-Math.exp(-Math.max(0,links-10)/60));
  return {mass,stiffness:48+seed%35,damping:(2.1+((seed>>>8)%16)/10)*Math.sqrt(mass),strength:(.7+((seed>>>16)%60)/100)/mass**.42,direction:seed%2? -1:1};
}
export function recursiveCount(library,id) {
  const descendants=new Set([id]);let size=-1;
  while(size!==descendants.size){size=descendants.size;for(const b of library.buckets)if(descendants.has(b.parentID))descendants.add(b.id);}
  return library.links.filter(l=>descendants.has(l.bucketID)).length;
}
export class Pendulum {
  angle=0;velocity=0;
  get resting(){return Math.abs(this.angle)<.08&&Math.abs(this.velocity)<.12;}
  jostle(delta,p){this.velocity=Math.max(-100,Math.min(100,this.velocity+delta*p.strength*.45));}
  advance(seconds,p){
    const dt=Math.max(0,Math.min(seconds,.05)),decay=p.damping/(2*p.mass),frequency=Math.sqrt(Math.max(.001,p.stiffness/p.mass-decay*decay));
    const coefficient=(this.velocity+decay*this.angle)/frequency,c=Math.cos(frequency*dt),s=Math.sin(frequency*dt),envelope=Math.exp(-decay*dt);
    const next=envelope*(this.angle*c+coefficient*s);
    this.velocity=envelope*((-decay*this.angle+coefficient*frequency)*c+(-decay*coefficient-this.angle*frequency)*s);
    this.angle=Math.max(-28,Math.min(28,next));
    if(this.resting){this.angle=0;this.velocity=0;}
  }
}
export function createBucketMotion(rail){
  const reduced=matchMedia('(prefers-reduced-motion: reduce)'),states=new Map();let frame=0,last=0,scrollX=rail.scrollLeft,scrollY=window.scrollY;
  const paint=state=>{state.img.style.transform=`rotate(${state.pendulum.angle.toFixed(3)}deg)`;};
  function tick(now){frame=0;const dt=last?Math.min((now-last)/1000,.05):1/60;last=now;let moving=false;
    for(const state of states.values()){state.pendulum.advance(dt,state.params);paint(state);moving ||= !state.pendulum.resting;}
    if(moving&&!reduced.matches&&!document.hidden)frame=requestAnimationFrame(tick);else last=0;
  }
  function start(){if(!frame&&!reduced.matches&&!document.hidden)frame=requestAnimationFrame(tick);}
  function kick(state,delta){if(reduced.matches||document.hidden)return;state.pendulum.jostle(delta,state.params);start();}
  function reset(){cancelAnimationFrame(frame);frame=0;last=0;for(const s of states.values()){s.pendulum.angle=0;s.pendulum.velocity=0;paint(s);}}
  rail.addEventListener('scroll',()=>{const delta=rail.scrollLeft-scrollX;scrollX=rail.scrollLeft;for(const s of states.values())kick(s,Math.max(-60,Math.min(60,-delta))*1.5);},{passive:true});
  window.addEventListener('scroll',()=>{const delta=window.scrollY-scrollY;scrollY=window.scrollY;for(const s of states.values())kick(s,Math.max(-50,Math.min(50,delta))*s.params.direction);},{passive:true});
  reduced.addEventListener('change',reset);document.addEventListener('visibilitychange',()=>{if(document.hidden)reset();});
  return {bind(entries){
    const keep=new Set(entries.map(e=>e.id));for(const id of states.keys())if(!keep.has(id))states.delete(id);
    for(const {id,count,img,button}of entries){let state=states.get(id);if(!state){state={pendulum:new Pendulum()};states.set(id,state);}state.img=img;state.params=parameters(id,count);paint(state);
      let previousX=null;
      button.addEventListener('pointerenter',()=>{previousX=null;kick(state,55*state.params.direction);});
      button.addEventListener('pointermove',event=>{if(previousX!==null)kick(state,Math.max(-25,Math.min(25,event.clientX-previousX))*2);previousX=event.clientX;},{passive:true});
      button.addEventListener('pointerleave',()=>{previousX=null;});
      button.addEventListener('focus',()=>kick(state,40*state.params.direction));
    }
    scrollX=rail.scrollLeft;if([...states.values()].some(s=>!s.pendulum.resting))start();
  }};
}
