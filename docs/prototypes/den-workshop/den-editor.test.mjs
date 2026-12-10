import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createDenEditor, placement, catalog } from './den-editor-state.mjs';

test('each furnishing moves within its declared floor or wall area', () => {
  for (const id of ['lamp', 'rug', 'cushion', 'frame']) {
    const den = createDenEditor();
    den.select(id);
    const initial = den.current;
    den.move({x: 1000, y: 1000});
    assert.notDeepEqual(den.current, initial);
    assert.equal(den.current.y, id === 'frame' ? 286 : 438);
    assert.equal(den.current.x, {lamp:584,rug:620,cushion:585,frame:530}[id]);
  }
  assert.equal(placement(catalog.frame, {x:0,y:0}).y, 234);
});

test('a purchase freezes both the original position and material until approval', () => {
  const den = createDenEditor();
  den.select('rug');
  den.move({x: 480, y: 412});
  den.recolor('clay');
  assert.equal(den.propose(), true);
  assert.equal(den.tokens, 40);
  den.select('frame');
  den.move({x: 450, y: 244});
  den.recolor('blue');
  assert.deepEqual(den.proposal, {id:'rug',x:480,y:412,finish:'clay'});
  den.approve();
  assert.equal(den.tokens, 28);
  assert.deepEqual(den.owned('rug'), {id:'rug',x:480,y:412,finish:'clay'});
  assert.equal(den.owned('frame'), null);
  assert.equal(den.approve(), false);
});

test('unmoved furnishings start inside the valid placement area', () => {
  for (const [id,item] of Object.entries(catalog)) {
    const den=createDenEditor();
    den.select(id);
    const {x,y}=den.current;
    assert(x>=item.limits[0][0] && x<=item.limits[0][1], id+' horizontal bounds');
    assert(y>=item.limits[1][0] && y<=item.limits[1][1], id+' vertical bounds');
    assert(den.propose());
    if(den.proposal)den.approve();
    assert.equal(den.owned(id).x,x);
    assert.equal(den.owned(id).y,y);
  }
});

test('free placement and edits to owned items support undo without spending tokens', () => {
  const den = createDenEditor();
  den.select('cushion');
  den.recolor('blue');
  assert.equal(den.propose(), true);
  assert.equal(den.proposal, null);
  den.move({x: 400, y: 408});
  den.undo();
  assert.deepEqual(den.owned('cushion'), {id:'cushion',x:544,y:396,finish:'blue'});
  den.recolor('linen');
  assert.equal(den.owned('cushion').finish, 'linen');
  den.undo();
  assert.equal(den.owned('cushion').finish, 'blue');
  assert.equal(den.tokens, 40);
});

test('invalid materials and nonfinite position inputs do not change the draft', () => {
  const den = createDenEditor();
  den.select('lamp');
  const initial = den.current;
  assert.equal(den.recolor('missing'), false);
  assert.equal(den.move({x:NaN,y:200}), false);
  assert.deepEqual(den.current, initial);
});

test('consumers cannot mutate the proposed position or approved furniture by reference', () => {
  const den = createDenEditor();
  den.select('lamp');
  den.propose();
  den.proposal.x = 0;
  den.approve();
  den.owned('lamp').finish = 'blue';
  assert.equal(den.owned('lamp').x, 488);
  assert.equal(den.owned('lamp').finish, 'original');
});
