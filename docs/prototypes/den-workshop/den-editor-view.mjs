import { catalog, finishes, placement, createDenEditor } from './den-editor-state.mjs';

export function mountDenEditor(root) {
  const q=s=>root.querySelector(s), all=s=>[...root.querySelectorAll(s)];
  const control=name=>q('[data-action="'+name+'"]');
  const scene=q('.scene canvas'), ctx=scene.getContext('2d');
  const den=q('[data-den]'), fox=q('[data-fox]'), props=q('[data-props]');
  const scratch=document.createElement('canvas'), tint=scratch.getContext('2d');
  const editor=createDenEditor(), labels={original:'Original',sage:'Sage',clay:'Clay',blue:'Dusk blue',linen:'Linen'};
  const masks={
    whole:['M465 0H1055L1049 115L1035 228L1022 354L1021 495H1000V568L451 573L454 503L441 487L446 451L461 441L451 421L466 399L447 379L468 356L452 321L467 293L448 262L460 242L451 220L468 184L455 154Z M471 16H864V231H806L801 278L763 282L764 240H470Z M916 66H1012V153H916Z',.73],
    accent:['M831 244H1033L1022 354L1021 495H1000V568H831Z',.73],
    bed:['M1127 510Q1129 499 1146 493L1178 487L1183 653L1667 662L1677 539Q1680 516 1738 486L1754 488L1746 654Q1744 673 1720 680L1165 663L1127 661Z M1184 550Q1270 605 1400 628L1638 655L1666 652L1672 565L1674 517Q1643 518 1602 532L1200 529Z',.60],
    quilt:['M1183 555Q1191 538 1230 523Q1242 497 1272 482Q1290 459 1334 453Q1388 440 1435 453Q1473 452 1515 475Q1556 450 1599 447Q1633 438 1667 451Q1702 448 1723 467L1687 512L1668 568Q1634 610 1585 628L1540 652Q1483 657 1414 639Q1363 625 1320 624Q1254 614 1208 587Z',.82]
  };
  let panel='paint', area='whole', saved={whole:'original',accent:'original',bed:'original',quilt:'original'};
  let draft={...saved}, paintProposal=null, review=false, drag=null, ready=false;
  const notice=text=>{q('.notice').textContent=text;};
  const dirty=()=>Object.keys(saved).some(k=>saved[k]!==draft[k]);
  const hasProposal=()=>Boolean(paintProposal||editor.proposal);
  const canMove=()=>ready&&panel==='shop'&&editor.current&&!review&&editor.proposal?.id!==editor.selected;

  function coat(color,key,exclude){
    if(!finishes[color])return;
    const [path,opacity]=masks[key];
    ctx.save();ctx.scale(960/1774,480/887);
    ctx.clip(new Path2D(path),'evenodd');
    if(exclude)ctx.clip(new Path2D('M0 0H1774V887H0Z '+masks.accent[0]),'evenodd');
    ctx.globalCompositeOperation='color';ctx.globalAlpha=opacity;ctx.fillStyle=finishes[color];ctx.fillRect(0,0,1774,887);
    ctx.globalCompositeOperation='screen';ctx.globalAlpha=color==='linen' ? .24 : .09;ctx.fillRect(0,0,1774,887);
    ctx.restore();
  }
  function dimensions(item,value){
    const depth=item.surface==='wall'?1:.91+(value.y-365)/310;
    const [w,h]=item.size.map(n=>n*depth);
    return [value.x-w/2,value.y-h,w,h];
  }
  function drawItem(value,preview){
    const item=catalog[value.id], [x,y,w,h]=dimensions(item,value);
    if(item.light){
      const glow=ctx.createRadialGradient(x+w/2,y+40,5,x+w/2,y+40,145);
      glow.addColorStop(0,'rgba(255,183,96,.38)');glow.addColorStop(1,'rgba(255,182,92,0)');
      ctx.fillStyle=glow;ctx.fillRect(x-125,y-110,340,300);
    }
    ctx.save();ctx.globalAlpha=preview ? .87 : 1;
    if(!finishes[value.finish])ctx.drawImage(props,...item.crop,x,y,w,h);
    else{
      const [sx,sy,sw,sh]=item.crop;
      scratch.width=sw;scratch.height=sh;
      tint.drawImage(props,...item.crop,0,0,sw,sh);
      tint.globalCompositeOperation='color';
      tint.fillStyle=finishes[value.finish];
      const [rx,ry,rw,rh]=item.colorRegion;
      tint.fillRect(rx*sw,ry*sh,rw*sw,rh*sh);
      tint.globalCompositeOperation='destination-in';
      tint.drawImage(props,...item.crop,0,0,sw,sh);
      if(item.keepRegion){
        const [kx,ky,kw,kh]=item.keepRegion.map((n,i)=>Math.round(n*(i%2?sh:sw)));
        tint.globalCompositeOperation='source-over';
        tint.drawImage(props,sx+kx,sy+ky,kw,kh,kx,ky,kw,kh);
      }
      ctx.drawImage(scratch,x,y,w,h);
    }
    ctx.restore();
  }
  function render(){
    if(!ready)return;
    ctx.drawImage(den,0,0,960,480);
    const paint=review?(paintProposal??saved):panel==='paint'?draft:saved;
    coat(paint.whole,'whole',paint.accent!==paint.whole);
    if(paint.accent!==paint.whole)coat(paint.accent,'accent');
    coat(paint.bed,'bed');coat(paint.quilt,'quilt');
    const selected=editor.current, quote=editor.proposal;
    const active=review?quote:panel==='shop'&&selected?{...selected,...drag?.point}:null;
    const objects=Object.keys(catalog).map(id=>active?.id===id?active:editor.owned(id)).filter(Boolean);
    objects.sort((a,b)=>(catalog[a.id].surface==='wall'?0:a.y)-(catalog[b.id].surface==='wall'?0:b.y));
    for(const object of objects)drawItem(object,active?.id===object.id&&!editor.owned(object.id));
    ctx.drawImage(fox,140,276,178,120);
    q('.scene-label').textContent=review&&hasProposal()?'Partner preview':panel==='paint'&&dirty()?'Color preview':
      active&&!editor.owned(active.id)?'Trying '+catalog[active.id].title.toLowerCase():'Shared room';
    q('.balance').textContent=editor.tokens+' den tokens';
    q('.placement').hidden=!canMove();
    scene.classList.toggle('is-placing',Boolean(canMove()));
    scene.classList.toggle('is-dragging',Boolean(drag));
    q('.placement .overline').textContent=selected?'Place '+catalog[selected.id].title.toLowerCase():'Place item';
    q('.placement p:not(.overline)').textContent=selected?
      'Drag it on the '+catalog[selected.id].surface+' or use the arrows.':'';
    q('.finish').value=selected?.finish??'original';
    control('undo-lamp').disabled=!editor.canUndo;
    all('[data-paint]').forEach(b=>b.setAttribute('aria-pressed',String(draft[area]===b.dataset.paint)));
    all('[data-item]').forEach(b=>{
      const id=b.dataset.item;b.setAttribute('aria-pressed',String(id===editor.selected));
      b.querySelector('span').textContent=editor.owned(id)?'In the den':catalog[id].cost===0?'Free':catalog[id].cost+' tokens';
    });
    control('share-paint').disabled=!dirty()||hasProposal();
    control('reset').disabled=!dirty();
    const item=selected?catalog[selected.id]:null;
    control('share-item').disabled=!item||Boolean(editor.owned(selected.id))||hasProposal()||item.cost>editor.tokens;
    control('share-item').textContent=!item?'Choose an item to try':editor.owned(selected.id)?'In the shared den':
      item.cost===0?'Place free item':item.cost>editor.tokens?'Not enough tokens':'Propose purchase · '+item.cost+' tokens';
    control('clear-item').disabled=!selected&&!review;
    q('.approval').hidden=!hasProposal();
    control('review-proposal').hidden=review;
    q('.proposal').textContent=paintProposal?'Review these room colors?':quote?
      'Add '+catalog[quote.id].title.toLowerCase()+' in this spot and finish for '+catalog[quote.id].cost+' shared tokens?':'';
  }
  function changePanel(next){
    panel=next;drag=null;review=false;
    all('[data-panel]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.panel===panel)));
    q('.painter').hidden=panel!=='paint';q('.shop').hidden=panel!=='shop';
    notice(panel==='paint'?'Preview paint, bed wood, or quilt fabric.':'Choose an item to try its placement and finish.');render();
  }
  all('[data-panel]').forEach(b=>b.addEventListener('click',()=>changePanel(b.dataset.panel)));
  q('.paint-area').addEventListener('change',e=>{area=e.target.value;render();});
  all('[data-paint]').forEach(b=>b.addEventListener('click',()=>{
    const color=b.dataset.paint;
    draft={...draft,[area]:color};
    if(area==='whole')draft.accent=color;
    notice('Color preview only. Your shared room hasn’t changed.');render();
  }));
  q('.catalog').replaceChildren(...Object.entries(catalog).map(([id,item])=>{
    const b=document.createElement('button');b.type='button';b.dataset.item=id;b.setAttribute('aria-pressed','false');
    const thumb=document.createElement('canvas');thumb.width=104;thumb.height=62;thumb.setAttribute('aria-hidden','true');
    const name=document.createElement('strong');name.textContent=item.title;
    const cost=document.createElement('span');cost.textContent=item.cost?item.cost+' tokens':'Free';
    b.append(thumb,name,cost);
    b.addEventListener('click',()=>{
      editor.select(id);review=editor.proposal?.id===id;drag=null;
      notice(review?'This is the exact placement and finish your partner would see.':'Drag, tap to place, or choose a finish.');render();
    });return b;
  }));
  q('.finish').replaceChildren(...Object.entries(labels).map(([value,label])=>new Option(label,value)));
  q('.finish').addEventListener('change',e=>{if(canMove()&&editor.recolor(e.target.value)){notice('Finish changed.');render();}});
  control('share-paint').addEventListener('click',()=>{
    if(hasProposal()||!dirty())return;
    paintProposal={...draft};review=true;notice('Partner preview: the room stays unchanged until approval.');render();
  });
  control('reset').addEventListener('click',()=>{draft={...saved};review=false;notice('Color preview cleared.');render();});
  control('clear-item').addEventListener('click',()=>{editor.select(null);review=false;drag=null;notice('Item preview closed.');render();});
  control('share-item').addEventListener('click',()=>{
    if(hasProposal()||!editor.propose())return;
    review=Boolean(editor.proposal);
    notice(review?'Partner preview: placement and finish saved. No tokens spent yet.':'Free item added to the shared den.');render();
  });
  control('review-proposal').addEventListener('click',()=>{review=true;render();});
  control('approve').addEventListener('click',()=>{
    if(paintProposal){saved={...paintProposal};draft={...saved};paintProposal=null;notice('Approval simulated. Room colors applied.');}
    else if(editor.approve())notice('Approval simulated. Furnishing added to the shared den.');
    review=false;render();
  });
  control('cancel').addEventListener('click',()=>{
    paintProposal=null;editor.withdraw();review=false;notice('Proposal withdrawn. No shared changes made.');render();
  });
  for(const b of all('[data-nudge]'))b.addEventListener('click',()=>{
    if(!canMove())return;
    const [dx,dy]=b.dataset.nudge.split(',').map(Number), {x,y}=editor.current;
    if(editor.move({x:x+dx,y:y+dy})){notice('Item moved.');render();}
  });
  control('undo-lamp').addEventListener('click',()=>{if(canMove()&&editor.undo()){notice('Last edit undone.');render();}});
  const location=e=>{
    const r=scene.getBoundingClientRect();
    return {x:(e.clientX-r.left)*960/r.width,y:(e.clientY-r.top)*480/r.height};
  };
  scene.addEventListener('pointerdown',e=>{
    if(!canMove()||e.button!==0||drag)return;
    const value=editor.current,item=catalog[value.id],p=location(e),[x,y,w,h]=dimensions(item,value);
    const hit=p.x>=x-10&&p.x<=x+w+10&&p.y>=y-10&&p.y<=y+h+10;
    const inZone=item.surface==='floor'?p.y>=340:p.y>=126&&p.y<=322;
    if(!hit&&!inZone)return;
    drag={id:e.pointerId,offset:hit?{x:value.x-p.x,y:value.y-p.y}:{x:0,y:0},point:hit?{x:value.x,y:value.y}:placement(item,p)};
    scene.setPointerCapture(e.pointerId);render();
  });
  scene.addEventListener('pointermove',e=>{
    if(drag?.id!==e.pointerId)return;
    const p=location(e);
    drag.point=placement(catalog[editor.selected],{x:p.x+drag.offset.x,y:p.y+drag.offset.y});
    render();
  });
  const finishDrag=(e,commit)=>{
    if(drag?.id!==e.pointerId)return;
    const p=drag.point;drag=null;
    if(commit&&editor.move(p))notice('Item placed. You can undo the move.');
    render();
  };
  scene.addEventListener('pointerup',e=>finishDrag(e,true));
  scene.addEventListener('pointercancel',e=>finishDrag(e,false));
  scene.addEventListener('lostpointercapture',e=>finishDrag(e,false));
  return Promise.all([den.decode(),fox.decode(),props.decode()]).then(()=>{
    for(const tile of all('[data-item]')){
      const [x,y,w,h]=catalog[tile.dataset.item].crop,s=Math.min(98/w,57/h);
      tile.querySelector('canvas').getContext('2d').drawImage(props,x,y,w,h,(104-w*s)/2,61-h*s,w*s,h*s);
    }
    ready=true;render();
  }).catch(()=>notice('Room art couldn’t load.'));
}
