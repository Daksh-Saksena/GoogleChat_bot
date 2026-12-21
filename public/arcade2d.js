// Shared 60fps 2D Canvas Skill Arcade Engine (10 Visual Games for Solo & 1v1)
(function () {
  function mulberry32(a) {
    return function () {
      let t = (a += 0x6d2b79f5);
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  function createStage(container, w, h, hint) {
    container.innerHTML = '';
    const hud = document.createElement('div');
    hud.style.cssText = 'display:flex;justify-content:space-between;align-items:center;width:100%;max-width:' + w + 'px;margin:0 auto 8px;font-weight:800;font-size:14px;color:#e2e8f0;';
    const scoreEl = document.createElement('span');
    const infoEl = document.createElement('span');
    infoEl.style.color = '#94a3b8';
    infoEl.textContent = hint;
    hud.append(scoreEl, infoEl);

    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    canvas.style.cssText = 'display:block;margin:0 auto;border-radius:14px;background:#070b14;border:1px solid #2a3552;max-width:100%;touch-action:none;cursor:pointer;';
    container.append(hud, canvas);
    return { canvas, ctx: canvas.getContext('2d'), scoreEl, infoEl };
  }

  function makeProgressReporter(onProgress) {
    let lastSent = 0;
    return function (score, label, force) {
      const now = performance.now();
      if (force || now - lastSent > 900) {
        lastSent = now;
        if (typeof onProgress === 'function') onProgress(score, label);
      }
    };
  }

  // 1. NEON PLATFORMER DASH (Geometry Dash / Double-Jump Platformer)
  function initDash(container, opts) {
    const rng = mulberry32(opts.seed || 12345);
    const { canvas, ctx, scoreEl } = createStage(container, 560, 260, 'Space / Tap to Jump (Double Jump!)');
    const report = makeProgressReporter(opts.onProgress);
    const groundY = 215;
    let player = { x: 80, y: groundY - 28, w: 28, h: 28, vy: 0, jumps: 0, rot: 0 };
    let obstacles = [], platforms = [], particles = [];
    let dist = 0, speed = 4.6, over = false, nextSpawn = 260, raf = 0;

    function jump() {
      if (over) return;
      if (player.jumps < 2) {
        player.vy = player.jumps === 0 ? -11.2 : -9.8;
        player.jumps++;
        for (let i = 0; i < 8; i++) particles.push({ x: player.x + 14, y: player.y + 28, vx: -2 - Math.random() * 2, vy: Math.random() * 3 - 1, life: 18, c: '#38bdf8' });
      }
    }
    const onKey = (e) => { if (e.code === 'Space' || e.code === 'ArrowUp' || e.code === 'KeyW') { e.preventDefault(); jump(); } };
    window.addEventListener('keydown', onKey);
    canvas.addEventListener('pointerdown', jump);

    function end() {
      if (over) return;
      over = true;
      window.removeEventListener('keydown', onKey);
      cancelAnimationFrame(raf);
      const m = Math.floor(dist);
      const mult = m >= 1000 ? 4 : m >= 700 ? 2 : m >= 400 ? 1 : -1;
      opts.onFinish({
        score: m, label: m + 'm',
        outcome: mult > 0 ? 'win' : 'lose',
        multiplier: mult,
        summary: `Dashed ${m}m in Neon Platformer!`
      });
    }

    function loop() {
      if (over) return;
      speed = Math.min(9.5, 4.6 + dist * 0.003);
      dist += speed * 0.18;
      nextSpawn -= speed;
      if (nextSpawn <= 0) {
        const roll = rng();
        if (roll < 0.42) {
          obstacles.push({ x: 580, y: groundY - 28, w: 24, h: 28, type: 'spike' });
          nextSpawn = 165 + rng() * 140;
        } else if (roll < 0.72) {
          obstacles.push({ x: 580, y: groundY - 28, w: 22, h: 28, type: 'spike' });
          obstacles.push({ x: 604, y: groundY - 28, w: 22, h: 28, type: 'spike' });
          nextSpawn = 200 + rng() * 140;
        } else {
          const py = groundY - 68 - Math.floor(rng() * 35);
          platforms.push({ x: 580, y: py, w: 95, h: 12 });
          obstacles.push({ x: 615, y: groundY - 26, w: 24, h: 26, type: 'spike' });
          nextSpawn = 230 + rng() * 130;
        }
      }

      player.vy += 0.62;
      player.y += player.vy;
      let onSurf = false;
      if (player.y + player.h >= groundY) {
        player.y = groundY - player.h;
        player.vy = 0; player.jumps = 0; onSurf = true;
      }
      for (const p of platforms) {
        p.x -= speed;
        if (player.vy >= 0 && player.x + player.w > p.x + 4 && player.x < p.x + p.w - 4 && player.y + player.h >= p.y && player.y + player.h <= p.y + 18) {
          player.y = p.y - player.h; player.vy = 0; player.jumps = 0; onSurf = true;
        }
      }
      if (!onSurf) player.rot += 0.14; else player.rot = Math.round(player.rot / (Math.PI / 2)) * (Math.PI / 2);

      for (const o of obstacles) {
        o.x -= speed;
        if (player.x + 6 < o.x + o.w - 6 && player.x + player.w - 6 > o.x + 6 && player.y + 6 < o.y + o.h && player.y + player.h - 4 > o.y + 6) {
          end(); return;
        }
      }
      obstacles = obstacles.filter(o => o.x > -40);
      platforms = platforms.filter(p => p.x > -120);

      // Draw
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 560, 260);
      ctx.strokeStyle = '#1e293b'; ctx.lineWidth = 1;
      for (let gx = -((dist * 6) % 40); gx < 560; gx += 40) { ctx.beginPath(); ctx.moveTo(gx, 0); ctx.lineTo(gx, groundY); ctx.stroke(); }
      ctx.fillStyle = '#0f172a'; ctx.fillRect(0, groundY, 560, 45);
      ctx.strokeStyle = '#38bdf8'; ctx.lineWidth = 3; ctx.beginPath(); ctx.moveTo(0, groundY); ctx.lineTo(560, groundY); ctx.stroke();

      platforms.forEach(p => { ctx.fillStyle = '#818cf8'; ctx.fillRect(p.x, p.y, p.w, p.h); });
      obstacles.forEach(o => {
        ctx.fillStyle = '#f43f5e';
        ctx.beginPath(); ctx.moveTo(o.x, o.y + o.h); ctx.lineTo(o.x + o.w / 2, o.y); ctx.lineTo(o.x + o.w, o.y + o.h); ctx.closePath(); ctx.fill();
      });

      particles.forEach(pt => { pt.x += pt.vx; pt.y += pt.vy; pt.life--; ctx.fillStyle = pt.c; ctx.fillRect(pt.x, pt.y, 4, 4); });
      particles = particles.filter(pt => pt.life > 0);

      ctx.save();
      ctx.translate(player.x + player.w / 2, player.y + player.h / 2);
      ctx.rotate(player.rot);
      ctx.fillStyle = '#22d3ee'; ctx.fillRect(-14, -14, 28, 28);
      ctx.strokeStyle = '#fff'; ctx.lineWidth = 2; ctx.strokeRect(-14, -14, 28, 28);
      ctx.restore();

      const m = Math.floor(dist);
      scoreEl.textContent = `🏃 ${m}m` + (opts.mode === 'solo' ? ' (400m=1x • 700m=2x • 1000m=4x)' : '');
      report(m, m + 'm');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 2. CYBER FLAPPY
  function initFlappy(container, opts) {
    const rng = mulberry32(opts.seed || 54321);
    const { canvas, ctx, scoreEl } = createStage(container, 460, 340, 'Space / Tap to Flap');
    const report = makeProgressReporter(opts.onProgress);
    let bird = { x: 95, y: 150, vy: 0 }, pipes = [], score = 0, over = false, frame = 0, raf = 0;

    function flap() { if (!over) bird.vy = -6.6; }
    const onKey = (e) => { if (e.code === 'Space' || e.code === 'ArrowUp' || e.code === 'KeyW') { e.preventDefault(); flap(); } };
    window.addEventListener('keydown', onKey);
    canvas.addEventListener('pointerdown', flap);

    function end() {
      if (over) return; over = true;
      window.removeEventListener('keydown', onKey); cancelAnimationFrame(raf);
      const mult = score >= 20 ? 5 : score >= 12 ? 2.5 : score >= 6 ? 1 : -1;
      opts.onFinish({ score, label: score + ' pipes', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Cleared ${score} pipes in Cyber Flappy!` });
    }

    function loop() {
      if (over) return;
      frame++;
      if (frame % 82 === 1) {
        const gap = Math.max(88, 118 - score * 1.1);
        const topH = 42 + rng() * (340 - gap - 84);
        pipes.push({ x: 480, topH, gap, passed: false });
      }
      bird.vy += 0.34; bird.y += bird.vy;
      if (bird.y < 8 || bird.y > 332) { end(); return; }

      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 460, 340);
      for (const p of pipes) {
        p.x -= 2.8 + Math.min(1.5, score * 0.05);
        ctx.fillStyle = '#22c55e';
        ctx.fillRect(p.x, 0, 44, p.topH);
        ctx.fillRect(p.x, p.topH + p.gap, 44, 340 - (p.topH + p.gap));
        if (!p.passed && p.x + 44 < bird.x) { p.passed = true; score++; report(score, score + ' pipes'); }
        if (bird.x + 11 > p.x && bird.x - 11 < p.x + 44 && (bird.y - 11 < p.topH || bird.y + 11 > p.topH + p.gap)) { end(); return; }
      }
      pipes = pipes.filter(p => p.x > -60);

      ctx.save(); ctx.translate(bird.x, bird.y); ctx.rotate(Math.max(-0.5, Math.min(1.0, bird.vy * 0.09)));
      ctx.fillStyle = '#facc15'; ctx.beginPath(); ctx.arc(0, 0, 12, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#000'; ctx.beginPath(); ctx.arc(4, -3, 2.5, 0, Math.PI * 2); ctx.fill();
      ctx.restore();

      scoreEl.textContent = `🐦 ${score} pipes` + (opts.mode === 'solo' ? ' (6=1x • 12=2.5x • 20=5x)' : '');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 3. TURBO NEON SNAKE
  function initSnake(container, opts) {
    const rng = mulberry32(opts.seed || 11111);
    const { canvas, ctx, scoreEl } = createStage(container, 360, 360, 'Arrows / WASD (40s)');
    const report = makeProgressReporter(opts.onProgress);
    const N = 18, S = 20;
    let snake = [{ x: 9, y: 9 }, { x: 8, y: 9 }, { x: 7, y: 9 }];
    let dir = { x: 1, y: 0 }, nextDir = { x: 1, y: 0 };
    let score = 0, over = false, start = performance.now(), duration = 40000;
    let food = { x: Math.floor(rng() * N), y: Math.floor(rng() * N), gold: false };

    const spawnFood = () => {
      food = { x: Math.floor(rng() * N), y: Math.floor(rng() * N), gold: rng() < 0.2 };
    };
    const setD = (x, y) => { if (dir.x !== -x || dir.y !== -y) nextDir = { x, y }; };
    const onKey = (e) => {
      if (e.code === 'ArrowUp' || e.code === 'KeyW') { e.preventDefault(); setD(0, -1); }
      else if (e.code === 'ArrowDown' || e.code === 'KeyS') { e.preventDefault(); setD(0, 1); }
      else if (e.code === 'ArrowLeft' || e.code === 'KeyA') { e.preventDefault(); setD(-1, 0); }
      else if (e.code === 'ArrowRight' || e.code === 'KeyD') { e.preventDefault(); setD(1, 0); }
    };
    window.addEventListener('keydown', onKey);

    // Touch D-pad for mobile
    const pad = document.createElement('div');
    pad.style.cssText = 'display:flex;gap:6px;justify-content:center;margin-top:8px;';
    [['⬅️', -1, 0], ['⬆️', 0, -1], ['⬇️', 0, 1], ['➡️', 1, 0]].forEach(([lbl, dx, dy]) => {
      const b = document.createElement('button'); b.textContent = lbl;
      b.style.cssText = 'padding:8px 14px;border-radius:8px;background:#1e293b;color:#fff;border:1px solid #334155;font-size:16px;';
      b.onclick = () => setD(dx, dy); pad.appendChild(b);
    });
    container.appendChild(pad);

    let timer = null;
    function end(reason) {
      if (over) return; over = true;
      clearInterval(timer); window.removeEventListener('keydown', onKey);
      const mult = score >= 25 ? 5 : score >= 15 ? 2.5 : score >= 8 ? 1 : -1;
      opts.onFinish({ score, label: score + ' pts', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Scored ${score} pts in Turbo Snake (${reason})!` });
    }

    function step() {
      if (over) return;
      const rem = Math.max(0, Math.ceil((duration - (performance.now() - start)) / 1000));
      if (rem <= 0) { end('time up'); return; }
      dir = nextDir;
      const head = { x: snake[0].x + dir.x, y: snake[0].y + dir.y };
      if (head.x < 0 || head.x >= N || head.y < 0 || head.y >= N || snake.some(s => s.x === head.x && s.y === head.y)) {
        end('crashed'); return;
      }
      snake.unshift(head);
      if (head.x === food.x && head.y === food.y) {
        score += food.gold ? 3 : 1;
        spawnFood(); report(score, score + ' pts');
      } else {
        snake.pop();
      }
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 360, 360);
      ctx.fillStyle = food.gold ? '#f59e0b' : '#f43f5e';
      ctx.beginPath(); ctx.arc(food.x * S + S / 2, food.y * S + S / 2, 7, 0, Math.PI * 2); ctx.fill();
      snake.forEach((seg, i) => {
        ctx.fillStyle = i === 0 ? '#4ade80' : '#22c55e';
        ctx.fillRect(seg.x * S + 1, seg.y * S + 1, S - 2, S - 2);
      });
      scoreEl.textContent = `🐍 ${score} pts • ${rem}s` + (opts.mode === 'solo' ? ' (8=1x • 15=2.5x • 25=5x)' : '');
    }
    timer = setInterval(step, 105);
    step();
  }

  // 4. LASER BREAKOUT
  function initBreakout(container, opts) {
    const { canvas, ctx, scoreEl } = createStage(container, 460, 340, 'Move Mouse / Touch / Arrows');
    const report = makeProgressReporter(opts.onProgress);
    let paddle = { x: 185, w: 90 }, ball = { x: 230, y: 270, vx: 3.6, vy: -4.2 };
    let bricks = [], score = 0, lives = 2, over = false, raf = 0, keys = {};
    const cols = 8, rows = 4, colors = ['#f43f5e', '#f59e0b', '#22c55e', '#38bdf8'];
    for (let r = 0; r < rows; r++) for (let c = 0; c < cols; c++) bricks.push({ x: 14 + c * 54, y: 36 + r * 24, w: 48, h: 16, alive: true, c: colors[r] });
    const total = bricks.length;

    const onMove = (e) => {
      const rect = canvas.getBoundingClientRect();
      const cx = ((e.clientX - rect.left) / rect.width) * 460;
      paddle.x = Math.max(0, Math.min(460 - paddle.w, cx - paddle.w / 2));
    };
    const onKD = (e) => { keys[e.code] = true; };
    const onKU = (e) => { keys[e.code] = false; };
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('keydown', onKD); window.addEventListener('keyup', onKU);

    function end() {
      if (over) return; over = true;
      cancelAnimationFrame(raf);
      window.removeEventListener('keydown', onKD); window.removeEventListener('keyup', onKU);
      const pct = score / total;
      const mult = pct >= 1 ? 4 : pct >= 0.8 ? 2 : pct >= 0.5 ? 1 : -1;
      opts.onFinish({ score, label: `${score}/${total} bricks`, outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Smashed ${score}/${total} bricks in Laser Breakout!` });
    }

    function loop() {
      if (over) return;
      if (keys.ArrowLeft || keys.KeyA) paddle.x = Math.max(0, paddle.x - 6.5);
      if (keys.ArrowRight || keys.KeyD) paddle.x = Math.min(460 - paddle.w, paddle.x + 6.5);
      ball.x += ball.vx; ball.y += ball.vy;
      if (ball.x < 7 || ball.x > 453) ball.vx *= -1;
      if (ball.y < 7) ball.vy *= -1;
      if (ball.y > 304 && ball.y < 322 && ball.x > paddle.x && ball.x < paddle.x + paddle.w && ball.vy > 0) {
        const hit = (ball.x - (paddle.x + paddle.w / 2)) / (paddle.w / 2);
        ball.vx = hit * 5.6; ball.vy = -Math.min(6.4, Math.abs(ball.vy) * 1.03);
      }
      if (ball.y > 346) {
        lives--;
        if (lives <= 0) { end(); return; }
        ball = { x: paddle.x + paddle.w / 2, y: 280, vx: 3.5, vy: -4.2 };
      }
      for (const b of bricks) {
        if (!b.alive) continue;
        if (ball.x + 6 > b.x && ball.x - 6 < b.x + b.w && ball.y + 6 > b.y && ball.y - 6 < b.y + b.h) {
          b.alive = false; ball.vy *= -1; score++; report(score, `${score}/${total} bricks`);
          if (score >= total) { end(); return; }
          break;
        }
      }
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 460, 340);
      bricks.forEach(b => { if (b.alive) { ctx.fillStyle = b.c; ctx.fillRect(b.x, b.y, b.w, b.h); } });
      ctx.fillStyle = '#e2e8f0'; ctx.fillRect(paddle.x, 310, paddle.w, 12);
      ctx.fillStyle = '#facc15'; ctx.beginPath(); ctx.arc(ball.x, ball.y, 7, 0, Math.PI * 2); ctx.fill();
      scoreEl.textContent = `🧱 ${score}/${total} • ❤️ ${lives}`;
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 5. SPACE INVADERS / DODGER SHOOTER
  function initInvaders(container, opts) {
    const rng = mulberry32(opts.seed || 99999);
    const { canvas, ctx, scoreEl } = createStage(container, 460, 360, 'Move Mouse/Touch/Keys • Auto-Fire (30s)');
    const report = makeProgressReporter(opts.onProgress);
    let ship = { x: 230, y: 325 }, bullets = [], enemies = [], eBullets = [];
    let kills = 0, frame = 0, over = false, raf = 0, start = performance.now(), keys = {};

    const onMove = (e) => {
      const rect = canvas.getBoundingClientRect();
      ship.x = Math.max(18, Math.min(442, ((e.clientX - rect.left) / rect.width) * 460));
    };
    const onKD = (e) => { keys[e.code] = true; };
    const onKU = (e) => { keys[e.code] = false; };
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('keydown', onKD); window.addEventListener('keyup', onKU);

    function end(reason) {
      if (over) return; over = true; cancelAnimationFrame(raf);
      window.removeEventListener('keydown', onKD); window.removeEventListener('keyup', onKU);
      const mult = kills >= 32 ? 4 : kills >= 20 ? 2.5 : kills >= 12 ? 1 : -1;
      opts.onFinish({ score: kills, label: kills + ' kills', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Blasted ${kills} aliens in Space Invaders (${reason})!` });
    }

    function loop() {
      if (over) return;
      const rem = Math.max(0, Math.ceil((30000 - (performance.now() - start)) / 1000));
      if (rem <= 0) { end('survived'); return; }
      frame++;
      if (keys.ArrowLeft || keys.KeyA) ship.x = Math.max(18, ship.x - 5.5);
      if (keys.ArrowRight || keys.KeyD) ship.x = Math.min(442, ship.x + 5.5);
      if (frame % 11 === 0) bullets.push({ x: ship.x, y: ship.y - 14 });
      if (frame % 26 === 0) enemies.push({ x: 24 + rng() * 412, y: -15, vy: 1.5 + rng() * 1.4 });
      if (frame % 48 === 0 && enemies.length > 0) {
        const shooter = enemies[Math.floor(rng() * enemies.length)];
        eBullets.push({ x: shooter.x, y: shooter.y + 10, vy: 4.1 });
      }
      bullets.forEach(b => b.y -= 7.5);
      eBullets.forEach(b => b.y += b.vy);
      enemies.forEach(e => e.y += e.vy);

      for (const b of bullets) {
        for (const e of enemies) {
          if (!e.dead && Math.hypot(b.x - e.x, b.y - e.y) < 16) { e.dead = true; b.dead = true; kills++; report(kills, kills + ' kills'); }
        }
      }
      for (const b of eBullets) if (Math.hypot(b.x - ship.x, b.y - ship.y) < 15) { end('hit by laser'); return; }
      for (const e of enemies) if (!e.dead && (Math.hypot(e.x - ship.x, e.y - ship.y) < 20 || e.y > 350)) { end('breached'); return; }

      bullets = bullets.filter(b => !b.dead && b.y > -10);
      eBullets = eBullets.filter(b => b.y < 370);
      enemies = enemies.filter(e => !e.dead);

      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 460, 360);
      ctx.fillStyle = '#38bdf8'; bullets.forEach(b => ctx.fillRect(b.x - 2, b.y - 6, 4, 12));
      ctx.fillStyle = '#f43f5e'; eBullets.forEach(b => ctx.fillRect(b.x - 2, b.y - 5, 4, 10));
      ctx.fillStyle = '#a855f7'; enemies.forEach(e => { ctx.fillRect(e.x - 12, e.y - 10, 24, 18); });
      ctx.fillStyle = '#22d3ee';
      ctx.beginPath(); ctx.moveTo(ship.x, ship.y - 14); ctx.lineTo(ship.x - 14, ship.y + 12); ctx.lineTo(ship.x + 14, ship.y + 12); ctx.closePath(); ctx.fill();

      scoreEl.textContent = `👾 ${kills} kills • ${rem}s` + (opts.mode === 'solo' ? ' (12=1x • 20=2.5x • 32=4x)' : '');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 6. PRECISION TOWER STACKER
  function initStacker(container, opts) {
    const { canvas, ctx, scoreEl } = createStage(container, 380, 360, 'Space / Tap to Drop Block');
    const report = makeProgressReporter(opts.onProgress);
    let stack = [{ x: 110, w: 160, c: '#38bdf8' }];
    let cur = { x: 20, w: 160, vx: 3.4 }, over = false, raf = 0;
    const palette = ['#38bdf8', '#818cf8', '#a855f7', '#ec4899', '#f43f5e', '#f59e0b', '#22c55e'];

    function drop() {
      if (over) return;
      const top = stack[stack.length - 1];
      const left = Math.max(cur.x, top.x);
      const right = Math.min(cur.x + cur.w, top.x + top.w);
      const overlap = right - left;
      if (overlap <= 4) { end(); return; }
      const snappedW = Math.abs(cur.x - top.x) < 6 ? top.w : overlap;
      const snappedX = Math.abs(cur.x - top.x) < 6 ? top.x : left;
      stack.push({ x: snappedX, w: snappedW, c: palette[stack.length % palette.length] });
      const h = stack.length - 1;
      report(h, h + ' blocks');
      cur = { x: 10, w: snappedW, vx: Math.min(8.2, 3.4 + h * 0.25) };
    }
    const onKey = (e) => { if (e.code === 'Space') { e.preventDefault(); drop(); } };
    window.addEventListener('keydown', onKey);
    canvas.addEventListener('pointerdown', drop);

    function end() {
      if (over) return; over = true;
      window.removeEventListener('keydown', onKey); cancelAnimationFrame(raf);
      const h = stack.length - 1;
      const mult = h >= 20 ? 5 : h >= 14 ? 2.5 : h >= 8 ? 1 : -1;
      opts.onFinish({ score: h, label: h + ' blocks', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Stacked ${h} blocks high in Tower Stacker!` });
    }

    function loop() {
      if (over) return;
      cur.x += cur.vx;
      if (cur.x <= 0 || cur.x + cur.w >= 380) cur.vx *= -1;
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 380, 360);
      const bh = 22;
      const visible = stack.slice(-12);
      visible.forEach((b, i) => {
        const y = 330 - i * bh;
        ctx.fillStyle = b.c; ctx.fillRect(b.x, y, b.w, bh - 2);
      });
      const curY = 330 - visible.length * bh;
      ctx.fillStyle = '#facc15'; ctx.fillRect(cur.x, curY, cur.w, bh - 2);
      const h = stack.length - 1;
      scoreEl.textContent = `🏗️ Height: ${h}` + (opts.mode === 'solo' ? ' (8=1x • 14=2.5x • 20=5x)' : '');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 7. FLICK AIM TRAINER
  function initAim(container, opts) {
    const rng = mulberry32(opts.seed || 77777);
    const { canvas, ctx, scoreEl } = createStage(container, 500, 340, 'Click/Tap Targets Fast! (20s)');
    const report = makeProgressReporter(opts.onProgress);
    let score = 0, streak = 0, over = false, raf = 0, start = performance.now();
    let target = { x: 250, y: 170, r: 28, born: performance.now() };

    function spawn() {
      target = { x: 45 + rng() * 410, y: 45 + rng() * 250, r: 28, born: performance.now() };
    }
    canvas.addEventListener('pointerdown', (e) => {
      if (over) return;
      const rect = canvas.getBoundingClientRect();
      const x = ((e.clientX - rect.left) / rect.width) * 500;
      const y = ((e.clientY - rect.top) / rect.height) * 340;
      const d = Math.hypot(x - target.x, y - target.y);
      if (d <= target.r + 4) {
        streak++;
        const bullseye = d <= target.r * 0.4 ? 2 : 1;
        score += bullseye + Math.floor(streak / 5);
        report(score, score + ' pts');
        spawn();
      } else {
        streak = 0;
      }
    });

    function end() {
      if (over) return; over = true; cancelAnimationFrame(raf);
      const mult = score >= 45 ? 4 : score >= 30 ? 2.5 : score >= 18 ? 1 : -1;
      opts.onFinish({ score, label: score + ' pts', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Scored ${score} pts in Flick Aim Trainer!` });
    }

    function loop() {
      if (over) return;
      const rem = Math.max(0, (20000 - (performance.now() - start)) / 1000);
      if (rem <= 0) { end(); return; }
      const age = (performance.now() - target.born) / 1400;
      if (age >= 1) { streak = 0; spawn(); }
      target.r = Math.max(10, 30 * (1 - age * 0.55));
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 500, 340);
      ctx.fillStyle = '#ef4444'; ctx.beginPath(); ctx.arc(target.x, target.y, target.r, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#fff'; ctx.beginPath(); ctx.arc(target.x, target.y, target.r * 0.55, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#ef4444'; ctx.beginPath(); ctx.arc(target.x, target.y, target.r * 0.25, 0, Math.PI * 2); ctx.fill();
      scoreEl.textContent = `🎯 ${score} pts (x${streak} streak) • ${rem.toFixed(1)}s`;
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 8. HYPER RALLY PONG
  function initPong(container, opts) {
    const { canvas, ctx, scoreEl } = createStage(container, 500, 300, 'Move Mouse / Touch / W-S');
    const report = makeProgressReporter(opts.onProgress);
    let py = 115, ay = 115, ball = { x: 250, y: 150, vx: -4.2, vy: 2.6 };
    let pScore = 0, aScore = 0, rally = 0, bestRally = 0, over = false, raf = 0, keys = {};

    const onMove = (e) => {
      const rect = canvas.getBoundingClientRect();
      py = Math.max(0, Math.min(230, ((e.clientY - rect.top) / rect.height) * 300 - 35));
    };
    const onKD = (e) => { keys[e.code] = true; };
    const onKU = (e) => { keys[e.code] = false; };
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('keydown', onKD); window.addEventListener('keyup', onKU);

    function end() {
      if (over) return; over = true; cancelAnimationFrame(raf);
      window.removeEventListener('keydown', onKD); window.removeEventListener('keyup', onKU);
      if (opts.mode === 'versus') {
        opts.onFinish({ score: bestRally, label: bestRally + ' rally', outcome: 'win', multiplier: 1, summary: `Best Pong rally: ${bestRally} hits!` });
      } else {
        const won = pScore > aScore;
        const mult = won ? (aScore === 0 ? 3 : 1.5) : -1;
        opts.onFinish({ score: pScore, label: `${pScore}-${aScore}`, outcome: won ? 'win' : 'lose', multiplier: mult, summary: `Hyper Pong ${pScore}-${aScore}!` });
      }
    }

    function loop() {
      if (over) return;
      if (keys.ArrowUp || keys.KeyW) py = Math.max(0, py - 6.5);
      if (keys.ArrowDown || keys.KeyS) py = Math.min(230, py + 6.5);
      const aiSpeed = opts.mode === 'versus' ? 6.5 : 3.9;
      if (ay + 35 < ball.y) ay = Math.min(230, ay + aiSpeed); else ay = Math.max(0, ay - aiSpeed);

      ball.x += ball.vx; ball.y += ball.vy;
      if (ball.y < 7 || ball.y > 293) ball.vy *= -1;
      if (ball.x < 26 && ball.y > py && ball.y < py + 70 && ball.vx < 0) {
        ball.vx = Math.min(10.5, -ball.vx * 1.07);
        ball.vy = ((ball.y - (py + 35)) / 35) * 5.5;
        rally++; bestRally = Math.max(bestRally, rally);
        if (opts.mode === 'versus') report(bestRally, bestRally + ' rally');
      }
      if (ball.x > 474 && ball.y > ay && ball.y < ay + 70 && ball.vx > 0) {
        ball.vx = -Math.min(10.5, ball.vx * 1.04);
      }
      if (ball.x < 0) {
        if (opts.mode === 'versus') { end(); return; }
        aScore++; rally = 0;
        if (aScore >= 5) { end(); return; }
        ball = { x: 250, y: 150, vx: -4.2, vy: (Math.random() - 0.5) * 5 };
      } else if (ball.x > 500) {
        pScore++; rally = 0;
        if (pScore >= 5) { end(); return; }
        ball = { x: 250, y: 150, vx: 4.2, vy: (Math.random() - 0.5) * 5 };
      }

      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 500, 300);
      ctx.setLineDash([6, 6]); ctx.strokeStyle = '#334155'; ctx.beginPath(); ctx.moveTo(250, 0); ctx.lineTo(250, 300); ctx.stroke(); ctx.setLineDash([]);
      ctx.fillStyle = '#22d3ee'; ctx.fillRect(12, py, 10, 70);
      ctx.fillStyle = '#f43f5e'; ctx.fillRect(478, ay, 10, 70);
      ctx.fillStyle = '#facc15'; ctx.beginPath(); ctx.arc(ball.x, ball.y, 7, 0, Math.PI * 2); ctx.fill();
      scoreEl.textContent = opts.mode === 'versus' ? `🏓 Rally: ${rally} (Best: ${bestRally})` : `🏓 You ${pScore} - ${aScore} Bot (First to 5)`;
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 9. GRAVITY DODGE (Bullet-Hell Survival)
  function initAsteroids(container, opts) {
    const rng = mulberry32(opts.seed || 42424);
    const { canvas, ctx, scoreEl } = createStage(container, 460, 340, 'Steer Orb with Mouse / Touch / WASD');
    const report = makeProgressReporter(opts.onProgress);
    let me = { x: 230, y: 170 }, meteors = [], frame = 0, over = false, raf = 0, start = performance.now(), keys = {};

    const onMove = (e) => {
      const rect = canvas.getBoundingClientRect();
      me.x = Math.max(12, Math.min(448, ((e.clientX - rect.left) / rect.width) * 460));
      me.y = Math.max(12, Math.min(328, ((e.clientY - rect.top) / rect.height) * 340));
    };
    const onKD = (e) => { keys[e.code] = true; };
    const onKU = (e) => { keys[e.code] = false; };
    canvas.addEventListener('pointermove', onMove);
    window.addEventListener('keydown', onKD); window.addEventListener('keyup', onKU);

    function end() {
      if (over) return; over = true; cancelAnimationFrame(raf);
      window.removeEventListener('keydown', onKD); window.removeEventListener('keyup', onKU);
      const sec = Number(((performance.now() - start) / 1000).toFixed(1));
      const mult = sec >= 35 ? 5 : sec >= 22 ? 2.5 : sec >= 13 ? 1 : -1;
      opts.onFinish({ score: Math.round(sec * 10), label: sec + 's', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Survived ${sec}s in Gravity Dodge!` });
    }

    function loop() {
      if (over) return;
      frame++;
      const sec = (performance.now() - start) / 1000;
      if (keys.ArrowLeft || keys.KeyA) me.x = Math.max(12, me.x - 5);
      if (keys.ArrowRight || keys.KeyD) me.x = Math.min(448, me.x + 5);
      if (keys.ArrowUp || keys.KeyW) me.y = Math.max(12, me.y - 5);
      if (keys.ArrowDown || keys.KeyS) me.y = Math.min(328, me.y + 5);

      const rate = Math.max(8, 26 - Math.floor(sec * 0.7));
      if (frame % rate === 0) {
        const edge = Math.floor(rng() * 4);
        let x = 0, y = 0;
        if (edge === 0) { x = rng() * 460; y = -12; }
        else if (edge === 1) { x = 472; y = rng() * 340; }
        else if (edge === 2) { x = rng() * 460; y = 352; }
        else { x = -12; y = rng() * 340; }
        const ang = Math.atan2(me.y - y, me.x - x) + (rng() - 0.5) * 0.45;
        const spd = 2.4 + Math.min(3.8, sec * 0.12) + rng() * 1.4;
        meteors.push({ x, y, vx: Math.cos(ang) * spd, vy: Math.sin(ang) * spd, r: 8 + rng() * 7 });
      }

      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 460, 340);
      for (const m of meteors) {
        m.x += m.vx; m.y += m.vy;
        ctx.fillStyle = '#f97316'; ctx.beginPath(); ctx.arc(m.x, m.y, m.r, 0, Math.PI * 2); ctx.fill();
        if (Math.hypot(m.x - me.x, m.y - me.y) < m.r + 9) { end(); return; }
      }
      meteors = meteors.filter(m => m.x > -40 && m.x < 500 && m.y > -40 && m.y < 380);
      ctx.fillStyle = '#38bdf8'; ctx.beginPath(); ctx.arc(me.x, me.y, 10, 0, Math.PI * 2); ctx.fill();
      scoreEl.textContent = `☄️ ${sec.toFixed(1)}s` + (opts.mode === 'solo' ? ' (13s=1x • 22s=2.5x • 35s=5x)' : '');
      report(Math.round(sec * 10), sec.toFixed(1) + 's');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  // 10. NEON CROSSY DASH (Frogger)
  function initFrogger(container, opts) {
    const rng = mulberry32(opts.seed || 80808);
    const { canvas, ctx, scoreEl } = createStage(container, 440, 360, 'Arrows / WASD to Cross (40s)');
    const report = makeProgressReporter(opts.onProgress);
    const rows = 9, rowH = 40;
    let frog = { x: 205, row: 8 }, crossings = 0, over = false, raf = 0, start = performance.now();
    let cars = [];
    for (let r = 1; r <= 7; r++) {
      if (r === 4) continue; // safe median
      const dir = r % 2 === 0 ? 1 : -1;
      const spd = (1.8 + rng() * 2.1) * dir;
      const count = 2 + Math.floor(rng() * 2);
      for (let i = 0; i < count; i++) {
        cars.push({ row: r, x: (i * (440 / count)) + rng() * 50, w: 54, spd, c: dir > 0 ? '#f43f5e' : '#f59e0b' });
      }
    }

    function move(dx, drow) {
      if (over) return;
      frog.x = Math.max(10, Math.min(400, frog.x + dx * 36));
      frog.row = Math.max(0, Math.min(8, frog.row + drow));
      if (frog.row === 0) {
        crossings++; frog.row = 8; frog.x = 205;
        report(crossings, crossings + ' crossings');
      }
    }
    const onKey = (e) => {
      if (e.code === 'ArrowUp' || e.code === 'KeyW') { e.preventDefault(); move(0, -1); }
      else if (e.code === 'ArrowDown' || e.code === 'KeyS') { e.preventDefault(); move(0, 1); }
      else if (e.code === 'ArrowLeft' || e.code === 'KeyA') { e.preventDefault(); move(-1, 0); }
      else if (e.code === 'ArrowRight' || e.code === 'KeyD') { e.preventDefault(); move(1, 0); }
    };
    window.addEventListener('keydown', onKey);
    const pad = document.createElement('div');
    pad.style.cssText = 'display:flex;gap:6px;justify-content:center;margin-top:8px;';
    [['⬅️', -1, 0], ['⬆️', 0, -1], ['⬇️', 0, 1], ['➡️', 1, 0]].forEach(([lbl, dx, dr]) => {
      const b = document.createElement('button'); b.textContent = lbl;
      b.style.cssText = 'padding:8px 14px;border-radius:8px;background:#1e293b;color:#fff;border:1px solid #334155;font-size:16px;';
      b.onclick = () => move(dx, dr); pad.appendChild(b);
    });
    container.appendChild(pad);

    function end(reason) {
      if (over) return; over = true; cancelAnimationFrame(raf); window.removeEventListener('keydown', onKey);
      const mult = crossings >= 6 ? 5 : crossings >= 4 ? 2.5 : crossings >= 2 ? 1 : -1;
      opts.onFinish({ score: crossings, label: crossings + ' crossings', outcome: mult > 0 ? 'win' : 'lose', multiplier: mult, summary: `Completed ${crossings} crossings in Crossy Dash (${reason})!` });
    }

    function loop() {
      if (over) return;
      const rem = Math.max(0, Math.ceil((40000 - (performance.now() - start)) / 1000));
      if (rem <= 0) { end('time up'); return; }
      ctx.fillStyle = '#070b14'; ctx.fillRect(0, 0, 440, 360);
      ctx.fillStyle = 'rgba(34,197,94,0.22)'; ctx.fillRect(0, 0, 440, rowH);
      ctx.fillStyle = 'rgba(148,163,184,0.14)'; ctx.fillRect(0, 4 * rowH, 440, rowH); ctx.fillRect(0, 8 * rowH, 440, rowH);

      for (const c of cars) {
        c.x += c.spd * (1 + crossings * 0.1);
        if (c.x > 460) c.x = -c.w;
        if (c.x < -c.w - 10) c.x = 450;
        ctx.fillStyle = c.c; ctx.fillRect(c.x, c.row * rowH + 6, c.w, rowH - 12);
        if (c.row === frog.row && frog.x + 22 > c.x && frog.x < c.x + c.w) { end('splatted'); return; }
      }
      ctx.fillStyle = '#4ade80'; ctx.fillRect(frog.x, frog.row * rowH + 8, 24, 24);
      scoreEl.textContent = `🐸 ${crossings} crossings • ${rem}s` + (opts.mode === 'solo' ? ' (2=1x • 4=2.5x • 6=5x)' : '');
      raf = requestAnimationFrame(loop);
    }
    raf = requestAnimationFrame(loop);
  }

  window.ARCADE_2D = {
    dash: initDash,
    flappy: initFlappy,
    snake: initSnake,
    breakout: initBreakout,
    invaders: initInvaders,
    stacker: initStacker,
    aim: initAim,
    pong: initPong,
    asteroids: initAsteroids,
    frogger: initFrogger
  };
})();
