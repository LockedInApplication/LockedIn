export const finishes = Object.freeze({original:null,sage:'#859674',clay:'#bc715c',blue:'#718ca9',linen:'#d9c7a3'});
export const catalog = Object.freeze({
  lamp:    {title:'Amber lamp',cost:18,surface:'floor',origin:[488,396],limits:[[338,584],[365,438]],size:[86,251],crop:[181,3,119,314],colorRegion:[0,0,1,.27],light:true},
  rug:     {title:'Braided rug',cost:12,surface:'floor',origin:[464,436],limits:[[335,620],[390,438]],size:[304,81],crop:[488,92,465,153],colorRegion:[0,0,1,1]},
  cushion: {title:'Moss cushion',cost:0,surface:'floor',origin:[544,396],limits:[[340,585],[365,438]],size:[122,56],crop:[31,362,419,250],colorRegion:[0,0,1,1]},
  frame:   {title:'Memory frame',cost:8,surface:'wall',origin:[476,244],limits:[[306,530],[234,286]],size:[121,83],crop:[524,324,393,300],colorRegion:[0,0,1,1],keepRegion:[.16,.26,.69,.51]}
});

export function placement(item, {x,y}) {
  const limit = (n,[min,max]) => Math.max(min,Math.min(max,Math.round(n/4)*4));
  return {x:limit(x,item.limits[0]),y:limit(y,item.limits[1])};
}

export function createDenEditor() {
  const installed = new Map(), drafts = new Map(), history = new Map();
  let selected = null, proposal = null, tokens = 40;
  const snapshot = value => value ? {...value} : null;
  const current = () => drafts.get(selected) ?? installed.get(selected);
  function change(next) {
    const previous = current();
    if (!previous || proposal?.id === selected ||
        (previous.x===next.x && previous.y===next.y && previous.finish===next.finish)) return false;
    history.set(selected,previous);
    if (installed.has(selected)) installed.set(selected,next);
    else drafts.set(selected,next);
    return true;
  }
  return {
    get selected(){return selected;},
    get current(){return snapshot(current());},
    get tokens(){return tokens;},
    get proposal(){return snapshot(proposal);},
    get canUndo(){return history.has(selected)&&proposal?.id!==selected;},
    select(id){
      selected=Object.hasOwn(catalog,id)?id:null;
      if(selected&&!current()){
        const [x,y]=catalog[selected].origin;
        drafts.set(selected,{id:selected,...placement(catalog[selected],{x,y}),finish:'original'});
      }
    },
    owned(id){return snapshot(installed.get(id));},
    move(point){
      if(!current()||!Number.isFinite(point.x)||!Number.isFinite(point.y))return false;
      return change({...current(),...placement(catalog[selected],point)});
    },
    recolor(finish){
      if(!current()||!Object.hasOwn(finishes,finish))return false;
      return change({...current(),finish});
    },
    undo(){
      if(!history.has(selected)||proposal?.id===selected)return false;
      const previous=history.get(selected);
      if(installed.has(selected))installed.set(selected,previous);
      else drafts.set(selected,previous);
      history.delete(selected);
      return true;
    },
    propose(){
      if(!current()||proposal||installed.has(selected))return false;
      const {cost}=catalog[selected];
      if(cost>tokens)return false;
      if(cost===0){
        installed.set(selected,current()); drafts.delete(selected); history.delete(selected);
      }else proposal=snapshot(current());
      return true;
    },
    approve(){
      if(!proposal)return false;
      const {id}=proposal;
      tokens-=catalog[id].cost;
      installed.set(id,proposal); drafts.delete(id); history.delete(id); proposal=null;
      return true;
    },
    withdraw(){proposal=null;}
  };
}
