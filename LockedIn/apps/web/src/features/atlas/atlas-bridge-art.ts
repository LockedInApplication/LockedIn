// Feet follow points measured on the original 2172 × 724 illustration.
const routes = [
  [[1010,369],[945,382],[870,400],[804,414],[732,426],[668,444]],
  [[1165,366],[1230,375],[1300,392],[1375,410],[1450,419],[1525,418]],
];
const paints = [
  { cloth:"#536652", folds:"#849075", trousers:"#413e35", skin:"#b98d69", hair:"#3f372d" },
  { cloth:"#936653", folds:"#c19875", trousers:"#464a49", skin:"#b28363", hair:"#46362a" },
];

function stroke(ink: CanvasRenderingContext2D, points: [number, number][], color: string, width: number) {
  ink.beginPath();
  ink.moveTo(...points[0]);
  for (const point of points.slice(1)) ink.lineTo(...point);
  ink.strokeStyle = color; ink.lineWidth = width; ink.stroke();
}

function drawWalker(ink: CanvasRenderingContext2D, index: 0 | 1, distance: number, headingOut: boolean, stride: number, stepping: number) {
  const route = routes[index], paint = paints[index];
  const position = distance * (route.length - 1);
  const segment = Math.min(route.length - 2, Math.floor(position));
  const mix = position - segment;
  const [x,y] = route[segment].map((value,i) => value + (route[segment + 1][i] - value) * mix);
  const direction = (index === 0 ? -1 : 1) * (headingOut ? 1 : -1);
  const step = Math.sin(stride) * stepping;
  const bob = (1 - Math.cos(stride * 2)) * 1.8 * stepping;
  ink.save(); ink.translate(x,y); ink.scale(direction,1);
  ink.lineCap = "round"; ink.lineJoin = "round";
  ink.fillStyle = "#4c3d2638"; ink.beginPath(); ink.ellipse(1,2,13,3,0,0,Math.PI*2); ink.fill();
  for (const side of [-1,1]) {
    const swing = step * side;
    const lift = Math.max(0, Math.cos(stride) * side) * 7 * stepping;
    const foot = 12 * swing + side * 3;
    stroke(ink, [[side*2,-31-bob],[6*swing+side*2,-15-lift*.55],[foot,-1-lift]], side === -1 ? "#575447" : paint.trousers, 6);
    stroke(ink, [[foot-1,-1-lift],[foot+5,-1-lift]], "#42382d", 4);
  }
  ink.translate(0,-bob);
  stroke(ink, [[-3,-49],[-7+step*6,-39],[-5+step*10,-32]], paint.folds, 5);
  ink.fillStyle = paint.cloth;
  ink.beginPath();
  ink.moveTo(-6,-53); ink.quadraticCurveTo(2,-56,7,-50);
  ink.quadraticCurveTo(6,-41,8,-29); ink.quadraticCurveTo(1,-27,-7,-30);
  ink.quadraticCurveTo(-9,-43,-6,-53); ink.fill();
  stroke(ink, [[-3,-50],[-4,-42],[-3,-32]], paint.folds, 1.8);
  stroke(ink, [[4,-49],[6-step*5,-40],[7-step*9,-32]], paint.cloth, 5);
  stroke(ink, [[7-step*9,-33],[8-step*9,-30]], paint.skin, 3);
  stroke(ink, [[1,-53],[1,-57]], paint.skin, 5);
  ink.fillStyle = paint.skin; ink.beginPath(); ink.ellipse(2,-61,5.5,7,.18,0,Math.PI*2); ink.fill();
  ink.fillStyle = paint.hair; ink.beginPath(); ink.ellipse(-.2,-64,5.6,4.6,-.27,0,Math.PI*2); ink.fill();
  stroke(ink, [[6,-61],[7.8,-60]], paint.skin, 1.7);
  ink.restore();
}

export function drawBridgeWalkers(ink: CanvasRenderingContext2D, distance: number, headingOut: boolean, stride: number, stepping: number) {
  const { width, height } = ink.canvas;
  ink.clearRect(0, 0, width, height);
  ink.save();
  ink.scale(width / 2172, height / 724);
  drawWalker(ink, 1, distance, headingOut, stride + .8, stepping);
  drawWalker(ink, 0, distance, headingOut, stride, stepping);
  ink.restore();
}
