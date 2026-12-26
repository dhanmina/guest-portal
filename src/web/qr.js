// Draws a small QR code. It fits up to 78 characters.
function qrDraw(canvas, words, dot) {
  var N = 33,
    on = [],
    fixed = [],
    i,
    j,
    k,
    bits = [],
    exp = [],
    log = [];
  for (i = 0; i < N; i++) {
    on.push(new Array(N).fill(0));
    fixed.push(new Array(N).fill(0));
  }
  function set(x, y, v) {
    if (x >= 0 && y >= 0 && x < N && y < N) {
      on[y][x] = v ? 1 : 0;
      fixed[y][x] = 1;
    }
  }
  // Turn the text into bits.
  function push(v, n) {
    while (n--) bits.push((v >> n) & 1);
  }
  push(4, 4);
  push(words.length, 8);
  for (i = 0; i < words.length; i++) push(words.charCodeAt(i), 8);
  push(0, Math.min(4, 640 - bits.length));
  while (bits.length % 8) bits.push(0);
  for (i = 0; bits.length < 640; i++) push(i % 2 ? 17 : 236, 8);
  var data = [];
  for (i = 0; i < 640; i += 8) data.push(parseInt(bits.slice(i, i + 8).join(""), 2));
  // Extra data, so the QR still scans when part of it is hard to read.
  for (i = 0, k = 1; i < 255; i++) {
    exp[i] = k;
    log[k] = i;
    k = (k * 2) ^ (k > 127 ? 285 : 0);
  }
  function mul(a, b) {
    return a && b ? exp[(log[a] + log[b]) % 255] : 0;
  }
  var gen = [1];
  for (i = 0; i < 20; i++) {
    var g = gen.concat(0);
    for (j = 0; j < gen.length; j++) g[j + 1] ^= mul(gen[j], exp[i]);
    gen = g;
  }
  var rest = new Array(20).fill(0);
  data.forEach(function (d) {
    var f = d ^ rest.shift();
    rest.push(0);
    for (j = 0; j < 20; j++) rest[j] ^= mul(gen[j + 1], f);
  });
  // The squares and lines that every QR has.
  [
    [3, 3],
    [N - 4, 3],
    [3, N - 4],
  ].forEach(function (c) {
    for (i = -4; i < 5; i++)
      for (j = -4; j < 5; j++) {
        k = Math.max(Math.abs(i), Math.abs(j));
        set(c[0] + i, c[1] + j, k !== 2 && k !== 4);
      }
  });
  for (i = -2; i < 3; i++)
    for (j = -2; j < 3; j++) set(26 + i, 26 + j, Math.max(Math.abs(i), Math.abs(j)) !== 1);
  for (i = 8; i < N - 8; i++) {
    set(i, 6, i % 2 === 0);
    set(6, i, i % 2 === 0);
  }
  function format(mask) {
    var d = 8 | mask,
      r = d;
    for (var n = 0; n < 10; n++) r = (r << 1) ^ ((r >> 9) * 1335);
    var b = ((d << 10) | r) ^ 21522,
      q = function (n) {
        return (b >> n) & 1;
      };
    for (n = 0; n < 6; n++) set(8, n, q(n));
    set(8, 7, q(6));
    set(8, 8, q(7));
    set(7, 8, q(8));
    for (n = 9; n < 15; n++) set(14 - n, 8, q(n));
    for (n = 0; n < 8; n++) set(N - 1 - n, 8, q(n));
    for (n = 8; n < 15; n++) set(8, N - 15 + n, q(n));
    set(8, N - 8, 1);
  }
  format(0);
  // Fill in the data from the bottom right, going up and down.
  var all = data.concat(rest),
    at = 0;
  for (var x = N - 1; x > 0; x -= 2) {
    if (x === 6) x = 5;
    for (i = 0; i < N; i++)
      for (j = 0; j < 2; j++) {
        var y = (x + 1) & 2 ? i : N - 1 - i;
        if (!fixed[y][x - j]) {
          on[y][x - j] = at < 800 ? (all[at >> 3] >> (7 - (at & 7))) & 1 : 0;
          at++;
        }
      }
  }
  for (i = 0; i < N; i++)
    for (j = 0; j < N; j++) if (!fixed[i][j] && (i + j) % 2 === 0) on[i][j] ^= 1;
  canvas.width = canvas.height = (N + 8) * dot;
  var c = canvas.getContext("2d");
  c.fillStyle = "#FFFFFF";
  c.fillRect(0, 0, canvas.width, canvas.width);
  c.fillStyle = "#14213D";
  for (i = 0; i < N; i++)
    for (j = 0; j < N; j++) if (on[i][j]) c.fillRect((j + 4) * dot, (i + 4) * dot, dot, dot);
}
