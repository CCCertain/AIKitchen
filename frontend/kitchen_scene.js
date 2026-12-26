'use strict';

/* Wechef 微厨 V2 · 实景 PBR 3D 厨房引擎
 * 空间骨架参考：半开放 U 型奶白+浅橡木日常厨房（餐桌远景 / 做饭中景 / 工位近景）
 * 光照模式：清晨 garden 侧光（morning）/ 傍晚长影暖光（dusk）/ 夜间柜底灯带+局部补光（night）
 * 交互原则：选中工位仅高亮与联动详情，不强抢镜头；点击「看近一点」才平滑拉近，所有过渡可随时打断。
 */
const kitchenScene = (() => {
  const width = 1280;
  const height = 760;

  /* 独立状态语义表（与 3D 材质强调色陶红 #B44932 解耦） */
  const STATUS_META = {
    idle:     { label: '',           color: '#6E7973', hex: 0x7a8780, priority: 0 },
    ready:    { label: '可开始',      color: '#35584A', hex: 0x35584a, priority: 2 },
    busy:     { label: '进行中',      color: '#2F6B54', hex: 0x2f6b54, priority: 4 },
    paused:   { label: '已暂停',      color: '#9A6B2F', hex: 0x9a6b2f, priority: 4 },
    due:      { label: '到点检查',    color: '#C2552D', hex: 0xc2552d, priority: 6 },
    queued:   { label: '待检查',      color: '#B86A28', hex: 0xb86a28, priority: 5 },
    held:     { label: '同步骤占用',  color: '#536259', hex: 0x536259, priority: 3 },
    complete: { label: '刚完成',      color: '#35584A', hex: 0x457a62, priority: 3 },
  };

  const TABLEWARE_COLORS = {
    porcelain: 0xfbf8f2,
    celadon:   0x9fb8ad,
    wood:      0xba8b5c,
  };

  /* Helper: convert sRGB hex to Linear Three.Color so sRGBEncoding renders true rich colors (not washed-out pastels!) */
  const srgb = (hex) => new THREE.Color(hex).convertSRGBToLinear();

  /* 三种做饭中景取景方案（用于 1440×900 与 390×844 对比验证） */
  const FRAMING_PRESETS = {
    // A：右前高 3/4 对角中景 — 完整展现左花园窗与水槽、中央灶台多锅（含陶红炖锅）、左下备菜板与右侧电饭锅
    A: {
      desktop: { yaw: 0.32, pitch: 0.39, dist: 5.95, target: [-0.18, 1.02, -0.52] },
      mobile:  { yaw: 0.20, pitch: 0.44, dist: 6.45, target: [-0.20, 0.98, -0.68] },
    },
    // B：正前微偏右餐桌边中景（参考 16/17）— 灶台与炖锅居中，左右 U 型翼对称呼应
    B: {
      desktop: { yaw: 0.06, pitch: 0.33, dist: 5.75, target: [-0.10, 1.05, -0.72] },
      mobile:  { yaw: 0.04, pitch: 0.40, dist: 6.20, target: [-0.12, 1.00, -0.80] },
    },
    // C：左前侧逆光工作台近中景 — 紧贴炒锅/炖锅手柄与木纹高光，右翼电器与置物架清晰
    C: {
      desktop: { yaw: -0.28, pitch: 0.36, dist: 5.45, target: [-0.10, 1.02, -0.66] },
      mobile:  { yaw: -0.18, pitch: 0.42, dist: 6.10, target: [-0.12, 0.98, -0.74] },
    },
  };

  /* 三种标准机位距离：餐桌远景(far) / 做饭中景(mid) / 预览中景(preview) */
  const DISTANCE_PRESETS = {
    far: {
      desktop: { yaw: 0.24, pitch: 0.22, dist: 7.35, target: [-0.08, 1.12, 0.25] },
      mobile:  { yaw: 0.16, pitch: 0.26, dist: 7.85, target: [-0.08, 1.08, 0.12] },
    },
    preview: {
      desktop: { yaw: 0.30, pitch: 0.38, dist: 5.85, target: [-0.18, 1.04, -0.50] },
      mobile:  { yaw: 0.20, pitch: 0.44, dist: 6.35, target: [-0.18, 1.00, -0.58] },
    },
  };

  /* 三种定向光照配置（真实冷暖层次与阴影对比，无厚黄滤镜） */
  const LIGHTING_PRESETS = {
    morning: {
      label: '清晨',
      bg: 0xdde3dc,
      fog: 0xe3e8e2,
      fogDensity: 0.010,
      exposure: 1.04,
      hemiSky: 0xf0f6ff,
      hemiGround: 0x9c8266,
      hemiIntensity: 0.68,
      sunColor: 0xfff6e5,
      sunIntensity: 1.85,
      sunPos: [-7.2, 5.6, 2.5],
      fillColor: 0xdbe8e6,
      fillIntensity: 0.34,
      underCabIntensity: 0.08,
      pendantIntensity: 0.06,
      skyTop: '#89bce0',
      skyMid: '#d4e9f7',
      skyBot: '#f3f4e2',
      gardenTint: '#4b783c',
      gardenLight: '#729e57',
      gardenDark: '#2c4a26',
    },
    dusk: {
      label: '傍晚',
      bg: 0x9a7d66,
      fog: 0xa68972,
      fogDensity: 0.016,
      exposure: 0.94,
      hemiSky: 0xdca57a,
      hemiGround: 0x4d3422,
      hemiIntensity: 0.36,
      sunColor: 0xff8f3d,
      sunIntensity: 2.55,
      sunPos: [-9.2, 2.05, 3.4],
      fillColor: 0x8ea0ba,
      fillIntensity: 0.18,
      underCabIntensity: 0.78,
      pendantIntensity: 0.65,
      skyTop: '#566487',
      skyMid: '#d97f50',
      skyBot: '#ffbe78',
      gardenTint: '#4c5930',
      gardenLight: '#8a733b',
      gardenDark: '#2b331d',
    },
    night: {
      label: '夜间',
      bg: 0x111720,
      fog: 0x131a24,
      fogDensity: 0.022,
      exposure: 0.86,
      hemiSky: 0x26354d,
      hemiGround: 0x1f1710,
      hemiIntensity: 0.22,
      sunColor: 0x5c7eb0,
      sunIntensity: 0.18,
      sunPos: [-6.5, 4.8, 2.0],
      fillColor: 0x3b4c63,
      fillIntensity: 0.12,
      underCabIntensity: 1.85,
      pendantIntensity: 1.45,
      skyTop: '#0d1522',
      skyMid: '#18263b',
      skyBot: '#253852',
      gardenTint: '#18261e',
      gardenLight: '#22352a',
      gardenDark: '#0f1913',
    },
  };

  let defaultFraming = 'A';
  try {
    const q = new URLSearchParams(window.location.search).get('cam');
    if (q && FRAMING_PRESETS[q.toUpperCase()]) defaultFraming = q.toUpperCase();
  } catch (_) {}

  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const easeOutCubic = (x) => 1 - Math.pow(1 - clamp(x, 0, 1), 3);
  const reducedMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;

  const camera = (immersive = false, mode = 'mid', framing = defaultFraming) => {
    const preset = mode === 'far'
      ? DISTANCE_PRESETS.far.desktop
      : mode === 'preview'
        ? DISTANCE_PRESETS.preview.desktop
        : (FRAMING_PRESETS[framing] || FRAMING_PRESETS.A).desktop;
    return {
      yaw: preset.yaw,
      pitch: preset.pitch,
      zoom: 5.25 / preset.dist,
      mode: immersive ? mode : 'preview',
      framing,
    };
  };

  /* ==================== PROCEDURAL PBR TEXTURES ==================== */
  let sharedTextures = null;
  function getTextures() {
    if (sharedTextures || typeof THREE === 'undefined') return sharedTextures;

    function makeOakWood({ base, grain, knot, planks = 6, vertical = false, subtle = false }) {
      const c = document.createElement('canvas');
      c.width = 512; c.height = 512;
      const ctx = c.getContext('2d');
      ctx.fillStyle = base;
      ctx.fillRect(0, 0, 512, 512);
      // Warm organic wood fibers along the long axis
      for (let i = 0; i < 240; i++) {
        const y = (i * 2.13 + Math.sin(i * 1.7) * 5 + 512) % 512;
        const alpha = subtle ? 0.035 : 0.065;
        ctx.fillStyle = i % 3 === 0 ? `rgba(110, 68, 34, ${alpha})` : `rgba(255, 240, 214, ${alpha * 0.7})`;
        if (vertical) ctx.fillRect(y, 0, 1 + (i % 3), 512);
        else ctx.fillRect(0, y, 512, 1 + (i % 3));
      }
      // Gentle curved grain lines
      ctx.strokeStyle = grain;
      ctx.lineWidth = 1.1;
      for (let g = 0; g < 26; g++) {
        const basePos = (g + 0.5) * (512 / 26);
        ctx.beginPath();
        for (let s = 0; s <= 16; s++) {
          const t = (s / 16) * 512;
          const wave = Math.sin(s * 0.65 + g * 1.3) * 4.5;
          if (vertical) {
            if (s === 0) ctx.moveTo(basePos + wave, t); else ctx.lineTo(basePos + wave, t);
          } else {
            if (s === 0) ctx.moveTo(t, basePos + wave); else ctx.lineTo(t, basePos + wave);
          }
        }
        ctx.stroke();
      }
      // Subtle plank seams
      ctx.strokeStyle = knot;
      ctx.lineWidth = 1.4;
      for (let p = 1; p < planks; p++) {
        const pos = (p / planks) * 512;
        ctx.beginPath();
        if (vertical) { ctx.moveTo(pos, 0); ctx.lineTo(pos, 512); }
        else { ctx.moveTo(0, pos); ctx.lineTo(512, pos); }
        ctx.stroke();
      }
      const tex = new THREE.CanvasTexture(c);
      tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    // Small matte-glazed cream square backsplash tiles (Ref 19/21)
    function makeSquareBacksplash() {
      const c = document.createElement('canvas');
      c.width = 512; c.height = 512;
      const ctx = c.getContext('2d');
      ctx.fillStyle = '#ddd6c9'; // warm subtle grout
      ctx.fillRect(0, 0, 512, 512);
      const count = 8;
      const cell = 512 / count;
      for (let r = 0; r < count; r++) {
        for (let col = 0; col < count; col++) {
          const delta = Math.round(Math.sin(r * 5.1 + col * 9.3) * 3);
          ctx.fillStyle = `rgb(${245 + delta}, ${241 + delta}, ${233 + delta})`;
          ctx.fillRect(col * cell + 2, r * cell + 2, cell - 4, cell - 4);
        }
      }
      const tex = new THREE.CanvasTexture(c);
      tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
      tex.repeat.set(4.5, 1.4);
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    function makeWovenMat() {
      const c = document.createElement('canvas');
      c.width = 256; c.height = 256;
      const ctx = c.getContext('2d');
      ctx.fillStyle = '#c8aa7e';
      ctx.fillRect(0, 0, 256, 256);
      for (let r = 10; r < 124; r += 6) {
        ctx.strokeStyle = r % 12 === 0 ? 'rgba(130, 95, 55, 0.42)' : 'rgba(244, 229, 198, 0.42)';
        ctx.lineWidth = 2.4;
        ctx.beginPath();
        ctx.arc(128, 128, r, 0, Math.PI * 2);
        ctx.stroke();
      }
      const tex = new THREE.CanvasTexture(c);
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    function makeContactShadow() {
      const c = document.createElement('canvas');
      c.width = 128; c.height = 128;
      const ctx = c.getContext('2d');
      const g = ctx.createRadialGradient(64, 64, 10, 64, 64, 62);
      g.addColorStop(0, 'rgba(30, 22, 14, 0.34)');
      g.addColorStop(0.65, 'rgba(30, 22, 14, 0.14)');
      g.addColorStop(1, 'rgba(30, 22, 14, 0)');
      ctx.fillStyle = g;
      ctx.fillRect(0, 0, 128, 128);
      return new THREE.CanvasTexture(c);
    }

    function makeSteam() {
      const c = document.createElement('canvas');
      c.width = 128; c.height = 128;
      const ctx = c.getContext('2d');
      const g = ctx.createRadialGradient(64, 64, 4, 64, 64, 58);
      g.addColorStop(0, 'rgba(255, 253, 248, 0.48)');
      g.addColorStop(0.55, 'rgba(255, 251, 244, 0.18)');
      g.addColorStop(1, 'rgba(255, 251, 244, 0)');
      ctx.fillStyle = g;
      ctx.fillRect(0, 0, 128, 128);
      return new THREE.CanvasTexture(c);
    }

    function makeGardenBackdrop(preset) {
      const c = document.createElement('canvas');
      c.width = 512; c.height = 384;
      const ctx = c.getContext('2d');
      const sky = ctx.createLinearGradient(0, 0, 0, 235);
      sky.addColorStop(0, preset.skyTop);
      sky.addColorStop(0.58, preset.skyMid);
      sky.addColorStop(1, preset.skyBot);
      ctx.fillStyle = sky;
      ctx.fillRect(0, 0, 512, 235);
      // Soft lawn ground
      const lawn = ctx.createLinearGradient(0, 230, 0, 384);
      lawn.addColorStop(0, preset.gardenLight);
      lawn.addColorStop(1, preset.gardenDark);
      ctx.fillStyle = lawn;
      ctx.fillRect(0, 230, 512, 154);
      // Garden fence silhouette (Ref 35)
      ctx.fillStyle = 'rgba(42, 48, 44, 0.36)';
      ctx.fillRect(0, 208, 512, 24);
      for (let x = 14; x < 512; x += 28) {
        ctx.fillRect(x, 200, 3, 34);
      }
      // Keep foliage grouped to the side so central window stays open & calm (Ref 35)
      const shrubs = [
        [62, 222, 68, 62, preset.gardenDark],
        [124, 232, 54, 48, preset.gardenTint],
        [430, 214, 76, 68, preset.gardenDark],
        [372, 232, 48, 42, preset.gardenTint],
        [478, 175, 58, 72, preset.gardenLight],
      ];
      for (const [cx, cy, rx, ry, col] of shrubs) {
        ctx.fillStyle = col;
        ctx.beginPath();
        ctx.ellipse(cx, cy, rx, ry, 0, 0, Math.PI * 2);
        ctx.fill();
      }
      const tex = new THREE.CanvasTexture(c);
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    const floor = makeOakWood({ base: '#be986e', grain: 'rgba(116, 76, 40, 0.14)', knot: 'rgba(98, 66, 36, 0.22)', planks: 8 });
    floor.repeat.set(3.2, 3.2);
    const oakX = makeOakWood({ base: '#cfa373', grain: 'rgba(128, 86, 46, 0.16)', knot: 'rgba(112, 74, 38, 0.20)', planks: 5, vertical: false });
    oakX.repeat.set(2.4, 1);
    const oakZ = makeOakWood({ base: '#cfa373', grain: 'rgba(128, 86, 46, 0.16)', knot: 'rgba(112, 74, 38, 0.20)', planks: 5, vertical: true });
    oakZ.repeat.set(1, 2.0);
    const oakDoor = makeOakWood({ base: '#c79b6c', grain: 'rgba(118, 78, 42, 0.12)', knot: 'rgba(104, 68, 36, 0.14)', planks: 4, vertical: true, subtle: true });
    const tableOak = makeOakWood({ base: '#d4aa7c', grain: 'rgba(122, 82, 44, 0.14)', knot: 'rgba(106, 70, 36, 0.18)', planks: 5, vertical: true });

    const gardens = {};
    for (const [key, preset] of Object.entries(LIGHTING_PRESETS)) {
      gardens[key] = makeGardenBackdrop(preset);
    }

    sharedTextures = {
      floor, oakX, oakZ, oakDoor, tableOak,
      tile: makeSquareBacksplash(),
      woven: makeWovenMat(),
      shadow: makeContactShadow(),
      steam: makeSteam(),
      gardens,
    };
    return sharedTextures;
  }

  /* ==================== 2D INTERACTIVE FALLBACK (NO WEBGL) ==================== */
  function createFallback(canvas, onSelect) {
    const ctx = canvas.getContext('2d');
    let stations = [];
    let statuses = new Map();
    let selectedId = '';
    let rects = [];
    let lighting = 'morning';

    function layout() {
      const w = Math.max(320, canvas.clientWidth || width);
      const h = Math.max(240, canvas.clientHeight || height);
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
      return { w, h };
    }

    function draw() {
      if (!ctx) return;
      const { w, h } = layout();
      const night = lighting === 'night';
      ctx.fillStyle = night ? '#1f282c' : '#f4efe6';
      ctx.fillRect(0, 0, w, h);

      // U-shaped counter schematic (leave room at top for floating lighting bar)
      const pad = Math.min(w, h) * 0.07;
      const topOffset = 58;
      const ux = pad, uy = topOffset, uw = w - pad * 2, uh = h - topOffset - pad;
      ctx.fillStyle = night ? '#2c373b' : '#ebe3d5';
      ctx.strokeStyle = night ? '#48585e' : '#c99b6d';
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.roundRect(ux, uy, uw, uh, 14);
      ctx.fill();
      ctx.stroke();

      // Label aligned cleanly on the right so top-left lighting bar never overlaps it
      ctx.fillStyle = night ? '#d5dcd7' : '#536259';
      ctx.font = '600 13px "PingFang SC", "Microsoft YaHei UI", sans-serif';
      ctx.textAlign = 'right';
      ctx.fillText('平面厨房视图（WebGL 降级模式 · 点击厨具查看工序）', ux + uw - 4, uy - 12);

      rects = [];
      const cols = Math.max(2, Math.min(4, Math.ceil(Math.sqrt(Math.max(1, stations.length)))));
      const rows = Math.max(1, Math.ceil(stations.length / cols));
      const gap = 12;
      const cardW = (uw - gap * (cols + 1)) / cols;
      const cardH = Math.min(76, (uh - gap * (rows + 1)) / rows);

      stations.forEach((st, i) => {
        const c = i % cols;
        const r = Math.floor(i / cols);
        const x = ux + gap + c * (cardW + gap);
        const y = uy + gap + r * (cardH + gap);
        const kind = statuses.get(st.id) || 'idle';
        const meta = STATUS_META[kind] || STATUS_META.idle;
        const active = st.id === selectedId;
        ctx.fillStyle = active ? (night ? '#35584a' : '#eef4f0') : (night ? '#253034' : '#fffdf8');
        ctx.strokeStyle = active ? '#35584a' : (kind === 'due' ? '#c2552d' : (night ? '#455459' : '#d6cfc2'));
        ctx.lineWidth = active || kind === 'due' ? 2.2 : 1.2;
        ctx.beginPath();
        ctx.roundRect(x, y, cardW, cardH, 10);
        ctx.fill();
        ctx.stroke();

        ctx.fillStyle = meta.color;
        ctx.beginPath();
        ctx.arc(x + 16, y + cardH / 2, 5, 0, Math.PI * 2);
        ctx.fill();

        ctx.fillStyle = active && night ? '#ffffff' : (night ? '#f0f3f0' : '#252d29');
        ctx.font = '600 14px "PingFang SC", "Microsoft YaHei UI", sans-serif';
        ctx.textAlign = 'left';
        ctx.fillText(st.id, x + 28, y + cardH / 2 - 2);

        ctx.fillStyle = kind === 'due' ? '#c2552d' : (night ? '#b7c4bd' : '#536259');
        ctx.font = '500 12px "PingFang SC", "Microsoft YaHei UI", sans-serif';
        ctx.fillText(meta.label || '空闲', x + 28, y + cardH / 2 + 16);

        rects.push({ id: st.id, x, y, w: cardW, h: cardH });
      });
    }

    canvas.addEventListener('click', (e) => {
      const r = canvas.getBoundingClientRect();
      const x = e.clientX - r.left;
      const y = e.clientY - r.top;
      const hit = rects.find((b) => x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h);
      if (hit) {
        selectedId = hit.id;
        draw();
        onSelect?.(hit.id);
      }
    });

    draw();
    return {
      isFallback: true,
      setModel(items) { stations = items || []; draw(); },
      setState(next, active) { statuses = next instanceof Map ? next : new Map(); selectedId = active || ''; draw(); },
      setLighting(mode) { if (LIGHTING_PRESETS[mode]) lighting = mode; draw(); },
      setFraming() {},
      setCameraMode() {},
      zoomToStation(id) { selectedId = id || selectedId; draw(); },
      returnOverview() {},
      setViewportInsets() {},
      changeView() {},
      resize: draw,
      reset() {},
      getState() { return { mode: 'fallback', lighting, zoomed: false, selectedId }; },
      dispose() {},
    };
  }

  /* ==================== MAIN THREE.JS PBR CONTROLLER ==================== */
  function create(canvas, view, onSelect, immersive = false, options = {}) {
    const forceFallback = (() => {
      try { return new URLSearchParams(window.location.search).get('fallback2d') === '1'; }
      catch (_) { return false; }
    })();
    if (forceFallback || typeof THREE === 'undefined') return createFallback(canvas, onSelect);

    let renderer;
    try {
      renderer = new THREE.WebGLRenderer({
        canvas,
        antialias: true,
        alpha: false,
        powerPreference: 'high-performance',
      });
    } catch (_) {
      return createFallback(canvas, onSelect);
    }

    const tex = getTextures();
    const scene = new THREE.Scene();
    let lightingMode = LIGHTING_PRESETS[options.lighting] ? options.lighting : 'morning';
    let framingId = FRAMING_PRESETS[options.framing] ? options.framing : defaultFraming;
    let cameraMode = options.mode || (immersive ? 'mid' : 'preview');
    const showPins = options.showPins !== false;
    const interactive = options.interactive !== false;

    const cam = new THREE.PerspectiveCamera(38, width / height, 0.12, 45);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.outputEncoding = THREE.sRGBEncoding;

    /* ---- Directional Sun + Ambient + Under-Cabinet Strip + Pendant ---- */
    const hemiLight = new THREE.HemisphereLight(0xf4f8ff, 0xc2a88d, 0.92);
    scene.add(hemiLight);

    const sunLight = new THREE.DirectionalLight(0xfff7e8, 1.85);
    sunLight.castShadow = true;
    sunLight.shadow.mapSize.set(1024, 1024);
    sunLight.shadow.camera.near = 0.8;
    sunLight.shadow.camera.far = 22;
    sunLight.shadow.camera.left = -5.5;
    sunLight.shadow.camera.right = 5.5;
    sunLight.shadow.camera.top = 5.0;
    sunLight.shadow.camera.bottom = -4.0;
    sunLight.shadow.bias = -0.0006;
    scene.add(sunLight);

    const fillLight = new THREE.DirectionalLight(0xeaf2f0, 0.45);
    fillLight.position.set(5.0, 4.2, 4.5);
    scene.add(fillLight);

    // Under-cabinet warm task lights along the cooktop & backsplash (Ref 11)
    const underCabL = new THREE.PointLight(0xffcf94, 0.18, 4.8, 1.8);
    underCabL.position.set(-1.1, 1.92, -1.78);
    scene.add(underCabL);
    const underCabR = new THREE.PointLight(0xffcf94, 0.18, 4.8, 1.8);
    underCabR.position.set(0.65, 1.92, -1.78);
    scene.add(underCabR);

    // Dining pendant light (Ref 11/12/31)
    const pendantLight = new THREE.PointLight(0xffd299, 0.12, 7.5, 1.6);
    pendantLight.position.set(0.0, 2.38, 2.85);
    scene.add(pendantLight);

    const stoveGlow = new THREE.PointLight(0x4ba8ff, 0, 1.9, 2.0);
    stoveGlow.position.set(-0.45, 1.05, -1.74);
    scene.add(stoveGlow);

    /* ---- Shared PBR Architectural Materials (sRGB->Linear calibrated for rich architectural depth) ---- */
    const matFloor      = new THREE.MeshStandardMaterial({ map: tex.floor, roughness: 0.54, metalness: 0.03 });
    const matOakX       = new THREE.MeshStandardMaterial({ map: tex.oakX, roughness: 0.40, metalness: 0.04 });
    const matOakZ       = new THREE.MeshStandardMaterial({ map: tex.oakZ, roughness: 0.40, metalness: 0.04 });
    const matOakDoor    = new THREE.MeshStandardMaterial({ map: tex.oakDoor, roughness: 0.50, metalness: 0.03 });
    const matTableOak   = new THREE.MeshStandardMaterial({ map: tex.tableOak, roughness: 0.44, metalness: 0.04 });
    const matCreamCab   = new THREE.MeshStandardMaterial({ color: srgb(0xebe5da), roughness: 0.62, metalness: 0.02 });
    const matCreamRecess = new THREE.MeshStandardMaterial({ color: srgb(0xded7c8), roughness: 0.66, metalness: 0.02 });
    const matWall       = new THREE.MeshStandardMaterial({ color: srgb(0xe8e2d7), roughness: 0.88, metalness: 0.0 });
    const matCeiling    = new THREE.MeshStandardMaterial({ color: srgb(0xf0ece3), roughness: 0.92, metalness: 0.0 });
    const matTile       = new THREE.MeshStandardMaterial({ map: tex.tile, roughness: 0.26, metalness: 0.04 });
    const matWindowFrm  = new THREE.MeshStandardMaterial({ color: srgb(0x202427), roughness: 0.42, metalness: 0.35 });
    const matCooktop    = new THREE.MeshStandardMaterial({ color: srgb(0x1b1e21), roughness: 0.22, metalness: 0.24 });
    const matHood       = new THREE.MeshStandardMaterial({ color: srgb(0x222629), roughness: 0.40, metalness: 0.38 });
    const matCastIron   = new THREE.MeshStandardMaterial({ color: srgb(0x292928), roughness: 0.46, metalness: 0.50 });
    const matSteel      = new THREE.MeshStandardMaterial({ color: srgb(0xbec4c6), roughness: 0.26, metalness: 0.84 });
    const matBrass      = new THREE.MeshStandardMaterial({ color: srgb(0xc4954e), roughness: 0.30, metalness: 0.80 });
    const matTerracotta = new THREE.MeshStandardMaterial({ color: srgb(0xb44932), roughness: 0.20, metalness: 0.12 });
    const matCeramic    = new THREE.MeshStandardMaterial({ color: srgb(0xf6f2e8), roughness: 0.24, metalness: 0.04 });
    const matBamboo     = new THREE.MeshStandardMaterial({ color: srgb(0xcfa569), roughness: 0.68, metalness: 0.02 });
    const matWoodHandle = new THREE.MeshStandardMaterial({ color: srgb(0x744726), roughness: 0.54, metalness: 0.04 });
    const matSageCloth  = new THREE.MeshStandardMaterial({ color: srgb(0x526b5c), roughness: 0.88, metalness: 0.0 });
    const matWoven      = new THREE.MeshStandardMaterial({ map: tex.woven, roughness: 0.88, metalness: 0.0 });
    const matOvenGlass  = new THREE.MeshStandardMaterial({ color: srgb(0x181b1e), roughness: 0.16, metalness: 0.26 });
    const matLedStrip   = new THREE.MeshBasicMaterial({ color: 0xffd7a1 });
    const matWindowBg   = new THREE.MeshBasicMaterial({ map: tex.gardens[lightingMode] });

    const addMesh = (geo, mat, [x, y, z], cast = true, recv = true, parent = scene) => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.castShadow = cast;
      m.receiveShadow = recv;
      parent.add(m);
      return m;
    };

    const addContactShadow = (x, y, z, rx, rz = rx, parent = scene) => {
      const m = new THREE.Mesh(
        new THREE.PlaneGeometry(rx, rz),
        new THREE.MeshBasicMaterial({ map: tex.shadow, transparent: true, opacity: 0.72, depthWrite: false })
      );
      m.rotation.x = -Math.PI / 2;
      m.position.set(x, y + 0.003, z);
      parent.add(m);
      return m;
    };

    /* ==================== ARCHITECTURAL U-SHAPED ROOM ==================== */
    // Warm oak floor & matte ceiling
    addMesh(new THREE.PlaneGeometry(11.6, 11.4), matFloor, [0, 0, 0.8], false, true).rotation.x = -Math.PI / 2;
    addMesh(new THREE.PlaneGeometry(9.2, 8.6), matCeiling, [0, 3.35, 0.2], false, false).rotation.x = Math.PI / 2;

    // Back wall + glazed cream square tile backsplash
    addMesh(new THREE.BoxGeometry(8.4, 3.4, 0.18), matWall, [0, 1.7, -2.34], false, true);
    addMesh(new THREE.PlaneGeometry(5.6, 1.24), matTile, [-0.08, 1.54, -2.23], false, true);

    // Right wall (warm oak veneer panel like Ref 16/17)
    addMesh(new THREE.BoxGeometry(0.18, 3.4, 6.2), matWall, [2.88, 1.7, 0.65], false, true);
    addMesh(new THREE.PlaneGeometry(4.2, 1.24), matTile, [2.78, 1.54, -0.35], false, true).rotation.y = -Math.PI / 2;

    // Left wall with wide black-framed Garden Picture Window (Ref 35 / 31)
    addMesh(new THREE.BoxGeometry(0.20, 1.02, 7.2), matWall, [-2.94, 0.51, 0.9], false, true);
    addMesh(new THREE.BoxGeometry(0.20, 0.62, 7.2), matWall, [-2.94, 3.09, 0.9], false, true);
    addMesh(new THREE.BoxGeometry(0.20, 1.82, 1.35), matWall, [-2.94, 1.90, -1.78], false, true);
    addMesh(new THREE.BoxGeometry(0.20, 1.82, 2.75), matWall, [-2.94, 1.90, 2.95], false, true);

    // Outdoor garden backdrop plane behind window
    const windowBackdrop = addMesh(new THREE.PlaneGeometry(3.45, 2.2), matWindowBg, [-3.28, 1.94, 0.25], false, false);
    windowBackdrop.rotation.y = Math.PI / 2;

    // Crisp matte black window frame + subtle horizontal mullion (Ref 35)
    addMesh(new THREE.BoxGeometry(0.16, 0.06, 2.76), matWindowFrm, [-2.88, 1.04, 0.24], true, true);
    addMesh(new THREE.BoxGeometry(0.16, 0.06, 2.76), matWindowFrm, [-2.88, 2.78, 0.24], true, true);
    addMesh(new THREE.BoxGeometry(0.16, 1.78, 0.06), matWindowFrm, [-2.88, 1.91, -1.11], true, true);
    addMesh(new THREE.BoxGeometry(0.16, 1.78, 0.06), matWindowFrm, [-2.88, 1.91, 1.59], true, true);
    addMesh(new THREE.BoxGeometry(0.06, 1.74, 0.04), matWindowFrm, [-2.88, 1.91, 0.62], false, false);

    // U-Shaped Base Cabinets + Long-Grain Natural Light Oak Countertops (y = 0.92)
    // Back run
    addMesh(new THREE.BoxGeometry(5.6, 0.86, 0.92), matCreamCab, [-0.04, 0.43, -1.76], true, true);
    addMesh(new THREE.BoxGeometry(5.68, 0.06, 0.98), matOakX, [-0.04, 0.89, -1.74], true, true);
    // Toe-kick recess
    addMesh(new THREE.BoxGeometry(5.5, 0.09, 0.06), matHood, [-0.04, 0.045, -1.32], false, true);

    // Base cabinet wood/cream doors + brass knobs along back run (Ref 16/17)
    [-2.0, -1.2, 0.62, 1.48].forEach((dx) => {
      addMesh(new THREE.BoxGeometry(0.74, 0.72, 0.03), matOakDoor, [dx, 0.45, -1.29], false, true);
      addMesh(new THREE.CylinderGeometry(0.015, 0.015, 0.025, 10), matBrass, [dx + 0.26, 0.68, -1.26], false, false).rotation.x = Math.PI / 2;
    });

    // Left wing counter (under garden window)
    addMesh(new THREE.BoxGeometry(0.92, 0.86, 2.75), matCreamCab, [-2.38, 0.43, 0.06], true, true);
    addMesh(new THREE.BoxGeometry(0.98, 0.06, 2.84), matOakZ, [-2.36, 0.89, 0.06], true, true);
    // Subtle cabinet door lines + hanging dark-sage kitchen towel under sink (Ref 35)
    [-0.75, 0.05, 0.85].forEach((dz) => {
      addMesh(new THREE.BoxGeometry(0.03, 0.72, 0.74), matCreamRecess, [-1.91, 0.45, dz], false, true);
    });
    const towel = addMesh(new THREE.BoxGeometry(0.03, 0.34, 0.18), matSageCloth, [-1.88, 0.62, -0.18], true, true);
    towel.rotation.z = 0.06;

    // Right wing counter (appliances bay)
    addMesh(new THREE.BoxGeometry(0.92, 0.86, 2.55), matCreamCab, [2.32, 0.43, -0.02], true, true);
    addMesh(new THREE.BoxGeometry(0.98, 0.06, 2.64), matOakZ, [2.30, 0.89, -0.02], true, true);
    [-0.72, 0.08, 0.88].forEach((dz) => {
      addMesh(new THREE.BoxGeometry(0.03, 0.72, 0.74), matOakDoor, [1.85, 0.45, dz], false, true);
    });

    // Front Peninsula Counter (connects kitchen to dining table — Ref 16/17)
    addMesh(new THREE.BoxGeometry(4.0, 0.86, 0.76), matCreamCab, [-0.45, 0.43, 1.38], true, true);
    addMesh(new THREE.BoxGeometry(4.12, 0.06, 0.84), matOakX, [-0.45, 0.89, 1.38], true, true);
    // Warm wood facing toward dining table
    addMesh(new THREE.BoxGeometry(3.96, 0.82, 0.04), matOakDoor, [-0.45, 0.44, 1.76], false, true);

    // Matte Cream-White Upper Cabinets + Sleek Dark Range Hood + Under-Cabinet LED Strip (Ref 16/11)
    [-2.02, -1.24, 0.78, 1.56, 2.34].forEach((ux) => {
      addMesh(new THREE.BoxGeometry(0.76, 1.06, 0.48), matCreamCab, [ux, 2.68, -2.01], true, true);
      addMesh(new THREE.BoxGeometry(0.68, 0.98, 0.02), matCreamRecess, [ux, 2.68, -1.76], false, true);
      addMesh(new THREE.CylinderGeometry(0.013, 0.013, 0.024, 10), matBrass, [ux + (ux < 0 ? 0.26 : -0.26), 2.26, -1.74], false, false).rotation.x = Math.PI / 2;
    });
    // Center hood cabinet + dark recessed hood
    addMesh(new THREE.BoxGeometry(1.22, 0.92, 0.48), matCreamCab, [-0.24, 2.75, -2.01], true, true);
    addMesh(new THREE.BoxGeometry(1.18, 0.14, 0.56), matHood, [-0.24, 2.22, -1.94], true, true);

    // Under-cabinet LED strip geometry (glows warmly in Dusk & Night)
    const ledStripL = addMesh(new THREE.BoxGeometry(1.5, 0.018, 0.04), matLedStrip, [-1.62, 2.14, -2.08], false, false);
    const ledStripR = addMesh(new THREE.BoxGeometry(2.1, 0.018, 0.04), matLedStrip, [1.54, 2.14, -2.08], false, false);

    // Right wall open oak shelf + restrained ceramic cups & one potted herb (Ref 19/21/35)
    addMesh(new THREE.BoxGeometry(0.28, 0.04, 1.55), matOakZ, [2.64, 1.88, -0.35], true, true);
    // Matte ceramic cups & stacked bowls (1 set)
    addMesh(new THREE.CylinderGeometry(0.075, 0.06, 0.08, 18), matCeramic, [2.62, 1.94, -0.82], true, true);
    addMesh(new THREE.CylinderGeometry(0.075, 0.06, 0.08, 18), matCeramic, [2.62, 2.01, -0.82], true, true);
    addMesh(new THREE.CylinderGeometry(0.048, 0.044, 0.095, 16), matCeramic, [2.62, 1.95, -0.58], true, true);
    addMesh(new THREE.CylinderGeometry(0.048, 0.044, 0.095, 16), matCeramic, [2.62, 1.95, -0.44], true, true);
    // One potted green herb on windowsill corner (kept off to side per Ref 35)
    const herbGroup = new THREE.Group();
    herbGroup.position.set(-2.56, 0.92, -0.96);
    scene.add(herbGroup);
    addContactShadow(0, 0, 0, 0.24, 0.24, herbGroup);
    addMesh(new THREE.CylinderGeometry(0.095, 0.072, 0.14, 16), matCreamRecess, [0, 0.07, 0], true, true, herbGroup);
    const matHerb = new THREE.MeshStandardMaterial({ color: 0x4e794c, roughness: 0.72 });
    const matHerbLight = new THREE.MeshStandardMaterial({ color: 0x699562, roughness: 0.72 });
    for (let k = 0; k < 7; k++) {
      const a = (k / 7) * Math.PI * 2;
      const leaf = addMesh(new THREE.SphereGeometry(0.055, 10, 8), k % 2 ? matHerb : matHerbLight, [Math.cos(a) * 0.055, 0.17 + (k % 3) * 0.025, Math.sin(a) * 0.055], true, false, herbGroup);
      leaf.scale.set(1.15, 0.72, 0.85);
    }

    // Foreground Oak Dining Table + Woven Placemats + Chairs + Slim Pendant (for Far Shot Refs 17/31/11)
    const diningGroup = new THREE.Group();
    diningGroup.position.set(-0.22, 0, 2.86);
    scene.add(diningGroup);
    addMesh(new THREE.BoxGeometry(1.78, 0.06, 2.15), matTableOak, [0, 0.74, 0], true, true, diningGroup);
    // Sturdy oak table legs
    [[-0.72, -0.84], [0.72, -0.84], [-0.72, 0.84], [0.72, 0.84]].forEach(([lx, lz]) => {
      addMesh(new THREE.BoxGeometry(0.08, 0.72, 0.08), matOakDoor, [lx, 0.36, lz], true, true, diningGroup);
    });
    // Woven round seagrass placemats (Ref 17)
    [[-0.44, -0.45], [0.44, -0.45], [-0.44, 0.45], [0.44, 0.45]].forEach(([mx, mz]) => {
      addMesh(new THREE.CylinderGeometry(0.24, 0.24, 0.008, 28), matWoven, [mx, 0.774, mz], false, true, diningGroup);
    });
    // Minimal ceramic fruit bowl center of table
    addMesh(new THREE.CylinderGeometry(0.16, 0.09, 0.08, 22), matCeramic, [0, 0.81, -0.02], true, true, diningGroup);
    // Oak bench on left & two chairs on right (Ref 17/18)
    addMesh(new THREE.BoxGeometry(0.38, 0.05, 1.55), matTableOak, [-1.18, 0.44, 0.05], true, true, diningGroup);
    addMesh(new THREE.BoxGeometry(0.05, 0.43, 0.32), matOakDoor, [-1.18, 0.215, -0.58], true, true, diningGroup);
    addMesh(new THREE.BoxGeometry(0.05, 0.43, 0.32), matOakDoor, [-1.18, 0.215, 0.68], true, true, diningGroup);
    [[-0.45], [0.48]].forEach(([cz]) => {
      addMesh(new THREE.BoxGeometry(0.42, 0.04, 0.42), matTableOak, [1.14, 0.45, cz], true, true, diningGroup);
      addMesh(new THREE.BoxGeometry(0.04, 0.38, 0.42), matTableOak, [1.33, 0.64, cz], true, true, diningGroup);
      addMesh(new THREE.BoxGeometry(0.04, 0.45, 0.04), matOakDoor, [0.96, 0.225, cz - 0.17], true, true, diningGroup);
      addMesh(new THREE.BoxGeometry(0.04, 0.45, 0.04), matOakDoor, [0.96, 0.225, cz + 0.17], true, true, diningGroup);
      addMesh(new THREE.BoxGeometry(0.04, 0.45, 0.04), matOakDoor, [1.31, 0.225, cz - 0.17], true, true, diningGroup);
      addMesh(new THREE.BoxGeometry(0.04, 0.45, 0.04), matOakDoor, [1.31, 0.225, cz + 0.17], true, true, diningGroup);
    });
    // Slim linear dark pendant bar over dining table (Ref 11 — visible only in Dining Far Shot so mid-shot stays 100% unobstructed)
    const pendantGroup = new THREE.Group();
    scene.add(pendantGroup);
    addMesh(new THREE.BoxGeometry(1.15, 0.04, 0.07), matHood, [-0.22, 2.52, 2.86], false, false, pendantGroup);
    addMesh(new THREE.BoxGeometry(1.06, 0.015, 0.04), matLedStrip, [-0.22, 2.495, 2.86], false, false, pendantGroup);
    addMesh(new THREE.CylinderGeometry(0.008, 0.008, 0.85, 8), matHood, [-0.66, 2.94, 2.86], false, false, pendantGroup);
    addMesh(new THREE.CylinderGeometry(0.008, 0.008, 0.85, 8), matHood, [0.22, 2.94, 2.86], false, false, pendantGroup);
    pendantGroup.visible = cameraMode === 'far';

    /* ---- Dynamic Cookware & Station Group ---- */
    const dynamicGroup = new THREE.Group();
    scene.add(dynamicGroup);

    // Subtle matte selection ring under active cookware
    const haloRing = new THREE.Mesh(
      new THREE.RingGeometry(0.29, 0.34, 40),
      new THREE.MeshBasicMaterial({ color: 0x35584a, side: THREE.DoubleSide, transparent: true, opacity: 0.86 })
    );
    haloRing.rotation.x = -Math.PI / 2;
    haloRing.visible = false;
    scene.add(haloRing);

    let clickTargets = [];
    let stationAnchors = new Map();
    let stationGroups = new Map();
    let animatedFlames = [];
    let steamParticles = [];
    let cookwareIndicators = [];
    let statuses = new Map();
    let selectedId = '';
    let hoveredId = '';
    let currentStations = [];

    /* ---- Smart Collision-Aware 3D Pin Layer ---- */
    let pinLayer = null;
    let pinNodes = new Map();
    function ensurePinLayer() {
      if (!showPins) return null;
      if (pinLayer && pinLayer.isConnected) return pinLayer;
      const host = canvas.parentElement;
      if (!host) return null;
      pinLayer = host.querySelector('.k3d-pin-layer');
      if (!pinLayer) {
        pinLayer = document.createElement('div');
        pinLayer.className = 'k3d-pin-layer';
        host.appendChild(pinLayer);
      }
      return pinLayer;
    }

    function rebuildPins() {
      const layer = ensurePinLayer();
      if (!layer) return;
      layer.innerHTML = '';
      pinNodes.clear();
      const primaryKinds = new Set([
        'wok', 'stockpot', 'steamer', 'frying_pan', 'rice_cooker',
        'board', 'prep', 'plate', 'oven', 'microwave', 'air_fryer', 'pressure_cooker', 'burner',
      ]);
      for (const st of currentStations) {
        if (!stationAnchors.has(st.id)) continue;
        if (!primaryKinds.has(st.kind) && !immersive) continue;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'k3d-pin';
        btn.dataset.station = st.id;
        btn.setAttribute('aria-label', st.id);
        btn.innerHTML = `<span class="k3d-pin-dot" aria-hidden="true"></span><span class="k3d-pin-name">${st.id}</span><span class="k3d-pin-state"></span>`;
        btn.addEventListener('click', (e) => {
          e.stopPropagation();
          /* 解耦规则：点击标注仅选中并联动面板，不强抢镜头 */
          selectedId = st.id;
          syncPinStyles();
          requestRender();
          onSelect?.(st.id);
        });
        layer.appendChild(btn);
        pinNodes.set(st.id, btn);
      }
      syncPinStyles();
    }

    function syncPinStyles() {
      for (const [id, btn] of pinNodes) {
        const st = statuses.get(id) || 'idle';
        const meta = STATUS_META[st] || STATUS_META.idle;
        const isSelected = id === selectedId;
        const isAlert = st === 'due' || st === 'queued';
        const isBusy = st === 'busy' || st === 'paused';
        const stateNode = btn.querySelector('.k3d-pin-state');
        stateNode.textContent = meta.label ? `· ${meta.label}` : '';
        stateNode.hidden = !meta.label;
        btn.querySelector('.k3d-pin-dot').style.backgroundColor = meta.color;
        btn.dataset.status = st;
        btn.classList.toggle('is-selected', isSelected);
        btn.classList.toggle('is-alert', isAlert);
        btn.classList.toggle('is-busy', isBusy);
        btn.classList.toggle('is-hovered', id === hoveredId);
        btn.setAttribute('aria-pressed', String(isSelected));
      }
    }

    /* ==================== BUILD DYNAMIC COOKWARE ==================== */
    function buildStations(stations, equipment = {}) {
      while (dynamicGroup.children.length) dynamicGroup.remove(dynamicGroup.children[0]);
      clickTargets = [];
      stationAnchors.clear();
      stationGroups.clear();
      animatedFlames = [];
      steamParticles = [];
      cookwareIndicators = [];
      currentStations = stations || [];

      const reg = (mesh, id) => { mesh.userData.station = id; clickTargets.push(mesh); return mesh; };
      const isInduction = equipment.stove === 'induction';
      const plateHex = TABLEWARE_COLORS[equipment.tableware] || TABLEWARE_COLORS.porcelain;
      const matPlate = new THREE.MeshStandardMaterial({ color: plateHex, roughness: 0.22, metalness: 0.04 });

      // Dark Glass Cooktop Deck (centered on back counter, Ref 16/19)
      const deckW = 1.48;
      addMesh(new THREE.BoxGeometry(deckW, 0.032, 0.74), matCooktop, [-0.28, 0.936, -1.72], true, true, dynamicGroup);
      // Subtle metallic front control knobs (gas) or touch bar (induction)
      if (!isInduction) {
        for (let k = 0; k < 4; k++) {
          const knob = addMesh(new THREE.CylinderGeometry(0.026, 0.03, 0.028, 16), matCastIron, [-0.74 + k * 0.31, 0.958, -1.42], true, true, dynamicGroup);
          addMesh(new THREE.BoxGeometry(0.008, 0.012, 0.026), matSteel, [0, 0.014, 0], false, false, knob);
        }
      } else {
        addMesh(new THREE.BoxGeometry(0.46, 0.006, 0.05), new THREE.MeshBasicMaterial({ color: 0x3b444b }), [-0.28, 0.954, -1.41], false, false, dynamicGroup);
      }

      const byKind = new Map();
      for (const st of currentStations) {
        if (!byKind.has(st.kind)) byKind.set(st.kind, []);
        byKind.get(st.kind).push(st);
      }

      const flameColor = isInduction ? 0xe8613a : 0x3ea8ff;
      stoveGlow.color.setHex(flameColor);

      const addSteam = (x, y, z, spread, maxH, count, id) => {
        const baseMat = new THREE.SpriteMaterial({ map: tex.steam, transparent: true, opacity: 0.34, depthWrite: false });
        for (let i = 0; i < count; i++) {
          const sp = new THREE.Sprite(baseMat.clone());
          const life = i / count;
          sp.position.set(x, y + life * maxH, z);
          sp.visible = false;
          dynamicGroup.add(sp);
          steamParticles.push({ sp, x, y, z, spread, maxH, life, phase: i * 1.43, id });
        }
      };

      // Stove burner coordinates (supports 1–4 burners)
      const burnerCoords = [[-0.68, -1.74], [0.12, -1.74], [-0.68, -1.52], [0.12, -1.52]];
      const burners = byKind.get('burner') || [];
      burners.forEach((st, idx) => {
        const [bx, bz] = burnerCoords[idx % burnerCoords.length];
        const g = new THREE.Group();
        g.position.set(bx, 0.954, bz);
        dynamicGroup.add(g);
        if (isInduction) {
          const ring = addMesh(new THREE.RingGeometry(0.14, 0.16, 28), new THREE.MeshBasicMaterial({ color: 0x5c666d, side: THREE.DoubleSide }), [0, 0.003, 0], false, false, g);
          ring.rotation.x = -Math.PI / 2;
          reg(ring, st.id);
        } else {
          const grate = addMesh(new THREE.TorusGeometry(0.165, 0.016, 8, 24), matCastIron, [0, 0.015, 0], true, true, g);
          grate.rotation.x = Math.PI / 2;
          reg(grate, st.id);
          for (let a = 0; a < 4; a++) {
            const prong = addMesh(new THREE.BoxGeometry(0.018, 0.024, 0.12), matCastIron, [0, 0.018, 0], true, false, g);
            prong.rotation.y = (a * Math.PI) / 4;
            reg(prong, st.id);
          }
        }
        const flame = addMesh(
          new THREE.TorusGeometry(0.105, 0.016, 8, 24),
          new THREE.MeshBasicMaterial({ color: flameColor, transparent: true, opacity: 0.78 }),
          [0, 0.018, 0], false, false, g
        );
        flame.rotation.x = Math.PI / 2;
        flame.visible = false;
        animatedFlames.push({ mesh: flame, id: st.id });
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(bx + 0.20, 1.18, bz + 0.18),
          root: new THREE.Vector3(bx, 0.955, bz),
          closeTarget: new THREE.Vector3(bx, 1.06, bz),
          closeDist: 2.05,
        });
      });

      // Slot allocator for stovetop cookware so real user quantities never overlap
      const potSlots = [
        [-0.68, -1.74], [0.12, -1.74], [-1.36, -1.72], [0.84, -1.72],
        [-0.68, -1.48], [0.12, -1.48], [1.42, -1.72], [-1.86, -1.72],
      ];
      let slotIdx = 0;
      const nextPotSlot = () => potSlots[slotIdx++ % potSlots.length];

      // 1. Cast-iron Wok(s)
      (byKind.get('wok') || []).forEach((st) => {
        const [wx, wz] = nextPotSlot();
        const g = new THREE.Group();
        g.position.set(wx, 0.96, wz);
        dynamicGroup.add(g);
        addContactShadow(0, -0.02, 0, 0.56, 0.56, g);
        const wokPts = [
          new THREE.Vector2(0.01, 0.0),
          new THREE.Vector2(0.13, 0.018),
          new THREE.Vector2(0.24, 0.095),
          new THREE.Vector2(0.30, 0.195),
          new THREE.Vector2(0.315, 0.205),
        ];
        const bowlMat = matCastIron.clone();
        bowlMat.side = THREE.DoubleSide;
        const bowl = addMesh(new THREE.LatheGeometry(wokPts, 32), bowlMat, [0, 0.02, 0], true, true, g);
        reg(bowl, st.id);
        // Riveted long oak handle + opposite helper ear
        const collar = addMesh(new THREE.CylinderGeometry(0.02, 0.024, 0.07, 10), matSteel, [-0.33, 0.225, 0.02], true, true, g);
        collar.rotation.z = 1.25;
        const mainHandle = addMesh(new THREE.CylinderGeometry(0.021, 0.026, 0.26, 12), matWoodHandle, [-0.46, 0.265, 0.03], true, true, g);
        mainHandle.rotation.z = 1.25;
        reg(mainHandle, st.id);
        const ear = addMesh(new THREE.TorusGeometry(0.045, 0.011, 8, 16, Math.PI), matCastIron, [0.31, 0.215, 0], true, false, g);
        ear.rotation.z = -Math.PI / 2;
        addSteam(wx, 1.24, wz, 0.12, 0.72, 7, st.id);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(wx - 0.04, 1.46, wz),
          root: new THREE.Vector3(wx, 0.96, wz),
          closeTarget: new THREE.Vector3(wx, 1.09, wz),
          closeDist: 1.95,
        });
      });

      // 2. Terracotta Enameled Dutch Oven / Stockpot (Memory Anchor #B44932 — Ref 19/21!)
      (byKind.get('stockpot') || []).forEach((st) => {
        const [px, pz] = nextPotSlot();
        const g = new THREE.Group();
        g.position.set(px, 0.96, pz);
        dynamicGroup.add(g);
        addContactShadow(0, -0.02, 0, 0.50, 0.50, g);
        // Enameled cast-iron body
        const body = addMesh(new THREE.CylinderGeometry(0.20, 0.185, 0.21, 32), matTerracotta, [0, 0.115, 0], true, true, g);
        reg(body, st.id);
        // Subtle cream enamel rim line
        const rim = addMesh(new THREE.TorusGeometry(0.20, 0.011, 10, 32), matCeramic, [0, 0.22, 0], false, true, g);
        rim.rotation.x = Math.PI / 2;
        // Domed terracotta lid + stepped concentric ring + brass finial knob
        const lid = addMesh(new THREE.CylinderGeometry(0.175, 0.205, 0.042, 32), matTerracotta, [0, 0.244, 0], true, true, g);
        reg(lid, st.id);
        const finial = addMesh(new THREE.CylinderGeometry(0.028, 0.018, 0.036, 16), matBrass, [0, 0.28, 0], true, true, g);
        reg(finial, st.id);
        // Sculpted side loop handles
        const lh = addMesh(new THREE.TorusGeometry(0.044, 0.012, 8, 16, Math.PI), matTerracotta, [-0.205, 0.18, 0], true, true, g);
        lh.rotation.z = Math.PI / 2;
        const rh = addMesh(new THREE.TorusGeometry(0.044, 0.012, 8, 16, Math.PI), matTerracotta, [0.205, 0.18, 0], true, true, g);
        rh.rotation.z = -Math.PI / 2;
        addSteam(px, 1.28, pz, 0.09, 0.65, 6, st.id);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(px, 1.48, pz),
          root: new THREE.Vector3(px, 0.96, pz),
          closeTarget: new THREE.Vector3(px, 1.12, pz),
          closeDist: 1.85,
        });
      });

      // 3. Steamer (Brushed Stainless Base + 2-Tier Bamboo Basket)
      (byKind.get('steamer') || []).forEach((st) => {
        const [sx, sz] = nextPotSlot();
        const g = new THREE.Group();
        g.position.set(sx, 0.96, sz);
        dynamicGroup.add(g);
        addContactShadow(0, -0.02, 0, 0.50, 0.50, g);
        reg(addMesh(new THREE.CylinderGeometry(0.20, 0.185, 0.17, 26), matSteel, [0, 0.095, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.21, 0.21, 0.14, 26), matBamboo, [0, 0.25, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.21, 0.21, 0.14, 26), matBamboo, [0, 0.40, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.16, 0.215, 0.06, 26), matBamboo, [0, 0.50, 0], true, true, g), st.id);
        addMesh(new THREE.TorusGeometry(0.04, 0.012, 8, 16, Math.PI), matWoodHandle, [0, 0.54, 0], true, false, g);
        addSteam(sx, 1.56, sz, 0.11, 0.68, 7, st.id);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(sx, 1.66, sz),
          root: new THREE.Vector3(sx, 0.96, sz),
          closeTarget: new THREE.Vector3(sx, 1.22, sz),
          closeDist: 2.05,
        });
      });

      // 4. Frying Pan(s)
      (byKind.get('frying_pan') || []).forEach((st) => {
        const [fx, fz] = nextPotSlot();
        const g = new THREE.Group();
        g.position.set(fx, 0.96, fz);
        dynamicGroup.add(g);
        addContactShadow(0, -0.02, 0, 0.48, 0.48, g);
        reg(addMesh(new THREE.CylinderGeometry(0.21, 0.18, 0.062, 28), matCastIron, [0, 0.036, 0], true, true, g), st.id);
        const rim = addMesh(new THREE.TorusGeometry(0.21, 0.008, 8, 28), matSteel, [0, 0.067, 0], false, false, g);
        rim.rotation.x = Math.PI / 2;
        const h = addMesh(new THREE.CylinderGeometry(0.017, 0.021, 0.28, 10), matWoodHandle, [0.31, 0.08, 0.04], true, true, g);
        h.rotation.z = -1.36;
        reg(h, st.id);
        addSteam(fx, 1.12, fz, 0.10, 0.55, 5, st.id);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(fx, 1.32, fz),
          root: new THREE.Vector3(fx, 0.96, fz),
          closeTarget: new THREE.Vector3(fx, 1.04, fz),
          closeDist: 1.95,
        });
      });

      // 5. Rice Cooker(s) on Right Wing Counter (Ref 16)
      const rightAppliancesZ = [-0.82, -0.20, 0.42, 0.96];
      let rightIdx = 0;
      (byKind.get('rice_cooker') || []).forEach((st) => {
        const rx = 2.24, rz = rightAppliancesZ[rightIdx++ % rightAppliancesZ.length];
        const g = new THREE.Group();
        g.position.set(rx, 0.92, rz);
        dynamicGroup.add(g);
        addContactShadow(0, 0, 0, 0.52, 0.52, g);
        reg(addMesh(new THREE.CylinderGeometry(0.21, 0.195, 0.25, 28), matCeramic, [0, 0.13, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.185, 0.212, 0.055, 28), matCeramic, [0, 0.28, 0], true, true, g), st.id);
        addMesh(new THREE.CylinderGeometry(0.042, 0.042, 0.02, 16), matSteel, [0.04, 0.315, -0.02], false, false, g);
        const led = addMesh(new THREE.BoxGeometry(0.075, 0.02, 0.015), new THREE.MeshBasicMaterial({ color: 0x35584a }), [-0.208, 0.17, 0], false, false, g);
        led.rotation.y = Math.PI / 2;
        cookwareIndicators.push({ mesh: led, id: st.id });
        addSteam(rx, 1.28, rz, 0.05, 0.45, 5, st.id);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(rx - 0.04, 1.44, rz),
          root: new THREE.Vector3(rx, 0.925, rz),
          closeTarget: new THREE.Vector3(rx, 1.09, rz),
          closeDist: 2.0,
        });
      });

      // 6. Built-in Oven under Cooktop (Ref 16)
      (byKind.get('oven') || []).forEach((st, idx) => {
        const ox = -0.28 + idx * 0.92, oz = -1.29;
        const g = new THREE.Group();
        g.position.set(ox, 0.45, oz);
        dynamicGroup.add(g);
        reg(addMesh(new THREE.BoxGeometry(0.76, 0.62, 0.06), matHood, [0, 0, 0], true, true, g), st.id);
        const glass = addMesh(new THREE.BoxGeometry(0.58, 0.36, 0.07), matOvenGlass.clone(), [0, -0.04, 0.01], false, false, g);
        reg(glass, st.id);
        addMesh(new THREE.BoxGeometry(0.54, 0.028, 0.055), matSteel, [0, 0.21, 0.045], true, false, g);
        cookwareIndicators.push({ mesh: glass, id: st.id, isOven: true });
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(ox, 0.86, oz + 0.14),
          root: new THREE.Vector3(ox, 0.45, oz),
          closeTarget: new THREE.Vector3(ox, 0.55, oz),
          closeDist: 2.15,
        });
      });

      // 7. Microwave + Extra Appliances on Right Wing & Back-Right Counter
      (byKind.get('microwave') || []).forEach((st) => {
        const mx = 2.24, mz = rightAppliancesZ[rightIdx++ % rightAppliancesZ.length];
        const g = new THREE.Group();
        g.position.set(mx, 0.92, mz);
        dynamicGroup.add(g);
        addContactShadow(0, 0, 0, 0.58, 0.44, g);
        reg(addMesh(new THREE.BoxGeometry(0.42, 0.32, 0.54), matCeramic, [0, 0.16, 0], true, true, g), st.id);
        reg(addMesh(new THREE.BoxGeometry(0.025, 0.22, 0.34), matOvenGlass, [-0.21, 0.16, -0.05], false, false, g), st.id);
        addMesh(new THREE.BoxGeometry(0.028, 0.18, 0.022), matBrass, [-0.225, 0.16, 0.16], false, false, g);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(mx - 0.08, 1.42, mz),
          root: new THREE.Vector3(mx, 0.925, mz),
          closeTarget: new THREE.Vector3(mx, 1.10, mz),
          closeDist: 2.1,
        });
      });

      const extraList = [
        ...(byKind.get('air_fryer') || []),
        ...(byKind.get('pressure_cooker') || []),
        ...(byKind.get('blender') || []),
        ...(byKind.get('kettle') || []),
      ];
      extraList.forEach((st) => {
        const ex = 2.24, ez = rightAppliancesZ[rightIdx++ % rightAppliancesZ.length];
        const g = new THREE.Group();
        g.position.set(ex, 0.92, ez);
        dynamicGroup.add(g);
        addContactShadow(0, 0, 0, 0.38, 0.38, g);
        const col = st.kind === 'air_fryer' ? 0x2f3533 : st.kind === 'kettle' ? 0xe7dfd2 : 0xd5dad6;
        reg(addMesh(new THREE.CylinderGeometry(0.135, 0.15, 0.28, 22), new THREE.MeshStandardMaterial({ color: col, roughness: 0.34, metalness: 0.22 }), [0, 0.145, 0], true, true, g), st.id);
        addMesh(new THREE.CylinderGeometry(0.12, 0.12, 0.03, 20), matSteel, [0, 0.295, 0], false, false, g);
        stationGroups.set(st.id, g);
        stationAnchors.set(st.id, {
          pin: new THREE.Vector3(ex - 0.04, 1.38, ez),
          root: new THREE.Vector3(ex, 0.925, ez),
          closeTarget: new THREE.Vector3(ex, 1.08, ez),
          closeDist: 1.95,
        });
      });

      // 8. Sink + Tall Brushed Steel Gooseneck Faucet under Garden Window (Ref 35)
      const sinkStation = (byKind.get('sink') || [])[0];
      const sinkGroup = new THREE.Group();
      sinkGroup.position.set(-2.34, 0.92, -0.18);
      dynamicGroup.add(sinkGroup);
      const basinOuter = addMesh(new THREE.BoxGeometry(0.56, 0.02, 0.78), matSteel, [0, 0.01, 0], false, true, sinkGroup);
      addMesh(new THREE.BoxGeometry(0.46, 0.015, 0.66), new THREE.MeshStandardMaterial({ color: 0x7a8082, roughness: 0.36, metalness: 0.72 }), [0, 0.016, 0], false, true, sinkGroup);
      addMesh(new THREE.CylinderGeometry(0.018, 0.022, 0.34, 14), matSteel, [-0.26, 0.18, 0], true, false, sinkGroup);
      const spout = addMesh(new THREE.TorusGeometry(0.085, 0.015, 10, 20, Math.PI), matSteel, [-0.175, 0.35, 0], true, false, sinkGroup);
      spout.rotation.y = 0;
      // Glass soap bottle next to faucet (Ref 35)
      addMesh(new THREE.CylinderGeometry(0.036, 0.038, 0.13, 14), matCeramic, [-0.26, 0.07, -0.26], true, true, sinkGroup);
      if (sinkStation) {
        reg(basinOuter, sinkStation.id);
        stationGroups.set(sinkStation.id, sinkGroup);
        stationAnchors.set(sinkStation.id, {
          pin: new THREE.Vector3(-2.30, 1.42, -0.18),
          root: new THREE.Vector3(-2.34, 0.93, -0.18),
          closeTarget: new THREE.Vector3(-2.34, 1.06, -0.18),
          closeDist: 2.05,
        });
      }

      // 9. Front-Left Cutting Board & Prep Zone (`board` & `备菜台`)
      const boardStation = (byKind.get('board') || [])[0];
      const prepStation = (byKind.get('prep') || [])[0];
      const boardTargetId = boardStation?.id || prepStation?.id || '备菜台';
      const boardGroup = new THREE.Group();
      boardGroup.position.set(-1.55, 0.92, 1.32);
      dynamicGroup.add(boardGroup);
      addContactShadow(0, 0, 0, 0.80, 0.56, boardGroup);
      const boardMesh = addMesh(new THREE.BoxGeometry(0.68, 0.04, 0.44), new THREE.MeshStandardMaterial({ color: 0xc2915c, roughness: 0.48 }), [0, 0.02, 0], true, true, boardGroup);
      reg(boardMesh, boardTargetId);
      // Clean chef's knife
      const blade = addMesh(new THREE.BoxGeometry(0.26, 0.008, 0.068), matSteel, [0.16, 0.048, 0.08], true, false, boardGroup);
      blade.rotation.y = -0.32;
      reg(blade, boardTargetId);
      const handle = addMesh(new THREE.BoxGeometry(0.13, 0.022, 0.032), matWoodHandle, [0.32, 0.052, 0.135], true, false, boardGroup);
      handle.rotation.y = -0.32;
      // Contextual fresh prep ingredients (green stalks + diced tomato cubes)
      const matVeggie = new THREE.MeshStandardMaterial({ color: 0x457947, roughness: 0.58 });
      const matTomato = new THREE.MeshStandardMaterial({ color: 0xc84b31, roughness: 0.42 });
      for (let s = 0; s < 3; s++) {
        const stalk = addMesh(new THREE.CylinderGeometry(0.011, 0.013, 0.28, 8), matVeggie, [-0.14, 0.05, -0.09 + s * 0.036], true, false, boardGroup);
        stalk.rotation.z = Math.PI / 2;
        stalk.rotation.y = 0.08;
      }
      for (let v = 0; v < 5; v++) {
        addMesh(new THREE.BoxGeometry(0.038, 0.032, 0.038), matTomato, [-0.16 + (v % 3) * 0.058, 0.056, 0.05 + Math.floor(v / 3) * 0.055], true, false, boardGroup);
      }
      stationGroups.set(boardTargetId, boardGroup);
      if (boardStation) {
        stationAnchors.set(boardStation.id, {
          pin: new THREE.Vector3(-1.58, 1.28, 1.26),
          root: new THREE.Vector3(-1.55, 0.93, 1.32),
          closeTarget: new THREE.Vector3(-1.55, 1.00, 1.32),
          closeDist: 1.95,
        });
      }
      if (prepStation) {
        stationAnchors.set(prepStation.id, {
          pin: new THREE.Vector3(-1.12, 1.18, 1.44),
          root: new THREE.Vector3(-1.42, 0.93, 1.32),
          closeTarget: new THREE.Vector3(-1.42, 1.00, 1.32),
          closeDist: 2.1,
        });
      }

      // 10. Front-Right Plating / Serving Area (`出餐台` + `prep_bowl`)
      const plateStation = (byKind.get('plate') || [])[0];
      const bowlStation = (byKind.get('prep_bowl') || [])[0];
      const plateGroup = new THREE.Group();
      plateGroup.position.set(0.48, 0.92, 1.34);
      dynamicGroup.add(plateGroup);
      addContactShadow(0, 0, 0, 0.86, 0.56, plateGroup);
      // Folded linen cloth under plating tray
      addMesh(new THREE.BoxGeometry(0.32, 0.012, 0.42), matSageCloth, [0.46, 0.006, 0.02], false, true, plateGroup);
      const tray = addMesh(new THREE.BoxGeometry(0.76, 0.028, 0.48), matOakDoor, [0, 0.016, 0], true, true, plateGroup);
      const p1 = addMesh(new THREE.CylinderGeometry(0.165, 0.125, 0.036, 26), matPlate, [-0.18, 0.048, 0.01], true, true, plateGroup);
      const p2 = addMesh(new THREE.CylinderGeometry(0.145, 0.11, 0.036, 26), matPlate, [0.16, 0.048, 0.04], true, true, plateGroup);
      const b1 = addMesh(new THREE.CylinderGeometry(0.088, 0.062, 0.068, 22), matPlate, [0.15, 0.065, -0.14], true, true, plateGroup);
      if (plateStation) {
        reg(tray, plateStation.id); reg(p1, plateStation.id); reg(p2, plateStation.id);
        stationGroups.set(plateStation.id, plateGroup);
        stationAnchors.set(plateStation.id, {
          pin: new THREE.Vector3(0.46, 1.24, 1.34),
          root: new THREE.Vector3(0.48, 0.93, 1.34),
          closeTarget: new THREE.Vector3(0.48, 1.00, 1.34),
          closeDist: 2.0,
        });
      }
      if (bowlStation) {
        reg(b1, bowlStation.id);
        stationAnchors.set(bowlStation.id, {
          pin: new THREE.Vector3(0.66, 1.20, 1.18),
          root: new THREE.Vector3(0.63, 0.93, 1.20),
          closeTarget: new THREE.Vector3(0.63, 1.00, 1.20),
          closeDist: 1.9,
        });
      }

      rebuildPins();
      requestRender();
    }

    /* ==================== LIGHTING MODE SWITCHER ==================== */
    function applyLighting(mode) {
      const preset = LIGHTING_PRESETS[mode] || LIGHTING_PRESETS.morning;
      lightingMode = LIGHTING_PRESETS[mode] ? mode : 'morning';
      scene.background = srgb(preset.bg);
      scene.fog = new THREE.FogExp2(srgb(preset.fog).getHex(), preset.fogDensity);
      renderer.toneMappingExposure = preset.exposure;

      hemiLight.color.copy(srgb(preset.hemiSky));
      hemiLight.groundColor.copy(srgb(preset.hemiGround));
      hemiLight.intensity = preset.hemiIntensity;

      sunLight.color.copy(srgb(preset.sunColor));
      sunLight.intensity = preset.sunIntensity;
      sunLight.position.set(...preset.sunPos);

      fillLight.color.copy(srgb(preset.fillColor));
      fillLight.intensity = preset.fillIntensity;

      underCabL.intensity = preset.underCabIntensity;
      underCabR.intensity = preset.underCabIntensity;
      pendantLight.intensity = preset.pendantIntensity;

      ledStripL.visible = preset.underCabIntensity > 0.25;
      ledStripR.visible = preset.underCabIntensity > 0.25;

      matWindowBg.map = tex.gardens[lightingMode];
      matWindowBg.needsUpdate = true;
      requestRender();
    }

    /* ==================== CAMERA STATE & INTERRUPTIBLE GLIDES ==================== */
    const isMobileCanvas = () => (canvas.clientWidth || window.innerWidth) < 720;
    function presetPose(mode = cameraMode, framing = framingId) {
      const bucket = isMobileCanvas() ? 'mobile' : 'desktop';
      if (mode === 'far') return DISTANCE_PRESETS.far[bucket];
      if (mode === 'preview') return DISTANCE_PRESETS.preview[bucket];
      return (FRAMING_PRESETS[framing] || FRAMING_PRESETS.A)[bucket];
    }

    const initPose = presetPose();
    const camState = {
      yaw: view?.yaw ?? initPose.yaw,
      pitch: view?.pitch ?? initPose.pitch,
      dist: initPose.dist,
      target: new THREE.Vector3(...initPose.target),
      zoomed: false,
      savedPose: null,
      glide: null, // { from, to, start, duration }
      insets: { top: 0, bottom: 0 },
    };

    function startGlide(toPose, duration = 560) {
      if (reducedMotion() || duration <= 0) {
        camState.glide = null;
        camState.yaw = toPose.yaw;
        camState.pitch = toPose.pitch;
        camState.dist = toPose.dist;
        camState.target.copy(toPose.target);
        requestRender();
        return;
      }
      camState.glide = {
        from: {
          yaw: camState.yaw,
          pitch: camState.pitch,
          dist: camState.dist,
          target: camState.target.clone(),
        },
        to: {
          yaw: toPose.yaw,
          pitch: toPose.pitch,
          dist: toPose.dist,
          target: toPose.target.clone(),
        },
        start: performance.now(),
        duration,
      };
      requestRender();
    }

    function cancelGlide() {
      camState.glide = null;
    }

    function zoomToStation(id) {
      const anchor = stationAnchors.get(id || selectedId);
      if (!anchor) return false;
      if (!camState.zoomed) {
        camState.savedPose = {
          yaw: camState.yaw,
          pitch: camState.pitch,
          dist: camState.dist,
          target: camState.target.clone(),
        };
      }
      camState.zoomed = true;
      selectedId = id || selectedId;
      syncPinStyles();
      // Gently angle toward the cookware without colliding with walls
      const idealYaw = anchor.root.x > 1.4 ? -0.45 : (anchor.root.x < -1.4 ? 0.52 : 0.16);
      startGlide({
        yaw: idealYaw,
        pitch: 0.42,
        dist: anchor.closeDist,
        target: anchor.closeTarget.clone(),
      }, 560);
      return true;
    }

    function returnOverview() {
      const targetPose = camState.savedPose || (() => {
        const p = presetPose(cameraMode, framingId);
        return { yaw: p.yaw, pitch: p.pitch, dist: p.dist, target: new THREE.Vector3(...p.target) };
      })();
      camState.zoomed = false;
      camState.savedPose = null;
      startGlide(targetPose, 520);
    }

    function setCameraMode(mode, instant = false) {
      cameraMode = mode;
      pendantGroup.visible = mode === 'far';
      camState.zoomed = false;
      camState.savedPose = null;
      const p = presetPose(mode, framingId);
      startGlide({
        yaw: p.yaw,
        pitch: p.pitch,
        dist: p.dist,
        target: new THREE.Vector3(...p.target),
      }, instant ? 0 : 620);
    }

    function setFraming(id, instant = false) {
      if (!FRAMING_PRESETS[id]) return;
      framingId = id;
      if (cameraMode === 'mid' && !camState.zoomed) {
        const p = presetPose('mid', framingId);
        startGlide({
          yaw: p.yaw,
          pitch: p.pitch,
          dist: p.dist,
          target: new THREE.Vector3(...p.target),
        }, instant ? 0 : 480);
      }
    }

    /* ==================== POINTER & WHEEL CONTROLS ==================== */
    const raycaster = new THREE.Raycaster();
    const pointer = new THREE.Vector2();
    const activePointers = new Map();
    let moved = false;

    function hitStation(clientX, clientY) {
      const rect = canvas.getBoundingClientRect();
      if (!rect.width || !rect.height) return '';
      pointer.x = ((clientX - rect.left) / rect.width) * 2 - 1;
      pointer.y = -((clientY - rect.top) / rect.height) * 2 + 1;
      raycaster.setFromCamera(pointer, cam);
      const hits = raycaster.intersectObjects(clickTargets, false);
      return hits[0]?.object?.userData?.station || '';
    }

    if (interactive) {
      canvas.addEventListener('pointerdown', (e) => {
        if (e.button !== 0) return;
        cancelGlide();
        moved = activePointers.size > 0;
        activePointers.set(e.pointerId, { startX: e.clientX, startY: e.clientY, x: e.clientX, y: e.clientY });
        try { canvas.setPointerCapture(e.pointerId); } catch (_) {}
      });

      canvas.addEventListener('pointermove', (e) => {
        const pt = activePointers.get(e.pointerId);
        if (!pt) {
          if (e.pointerType !== 'mouse') return;
          const cand = hitStation(e.clientX, e.clientY);
          if (cand !== hoveredId) {
            hoveredId = cand;
            canvas.classList.toggle('kitchen-at-station', Boolean(hoveredId));
            syncPinStyles();
          }
          return;
        }
        cancelGlide();
        const other = [...activePointers].find(([id]) => id !== e.pointerId)?.[1];
        if (other) {
          const oldD = Math.hypot(pt.x - other.x, pt.y - other.y);
          const newD = Math.hypot(e.clientX - other.x, e.clientY - other.y);
          if (oldD > 4) camState.dist = clamp(camState.dist * (oldD / Math.max(4, newD)), 1.65, 8.8);
        } else {
          const dx = e.clientX - pt.x;
          const dy = e.clientY - pt.y;
          if (Math.hypot(e.clientX - pt.startX, e.clientY - pt.startY) > 6) moved = true;
          camState.yaw = clamp(camState.yaw - dx * 0.0068, -1.28, 1.28);
          camState.pitch = clamp(camState.pitch + dy * 0.0052, 0.14, 1.08);
        }
        pt.x = e.clientX;
        pt.y = e.clientY;
        requestRender();
      });

      canvas.addEventListener('pointerup', (e) => {
        if (!activePointers.delete(e.pointerId) || moved) return;
        const st = hitStation(e.clientX, e.clientY);
        if (st) {
          /* 解耦：点击厨具仅选中与高亮，绝不强行推拉镜头 */
          selectedId = st;
          syncPinStyles();
          requestRender();
          onSelect?.(st);
        }
      });

      for (const ev of ['pointercancel', 'lostpointercapture']) {
        canvas.addEventListener(ev, (e) => activePointers.delete(e.pointerId));
      }

      canvas.addEventListener('wheel', (e) => {
        e.preventDefault();
        cancelGlide();
        camState.dist = clamp(camState.dist + e.deltaY * 0.0028, 1.65, 8.8);
        requestRender();
      }, { passive: false });
    }

    /* ==================== RESIZE & VISIBLE-AREA FRAMING ==================== */
    let lastW = 0, lastH = 0;
    function applyCameraProjection() {
      if (!lastW || !lastH) return;
      cam.aspect = lastW / lastH;
      // Shift view frustum smoothly so kitchen counter stays centered above bottom dock
      const netShiftY = (camState.insets.bottom - camState.insets.top) * 0.44;
      if (Math.abs(netShiftY) > 1) {
        cam.setViewOffset(lastW, lastH, 0, Math.round(netShiftY), lastW, lastH);
      } else {
        cam.clearViewOffset();
      }
      cam.updateProjectionMatrix();
    }

    function resize() {
      const host = canvas.parentElement;
      const w = Math.max(260, Math.round((immersive ? host?.clientWidth : canvas.clientWidth) || width));
      const h = Math.max(190, Math.round((immersive ? host?.clientHeight : canvas.clientHeight) || height));
      if (w === lastW && h === lastH) return;
      lastW = w;
      lastH = h;
      applyCameraProjection();
      renderer.setSize(w, h, false);
      requestRender();
    }

    const ro = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(() => resize()) : null;
    if (ro) ro.observe(canvas);

    /* ==================== COLLISION-AWARE PIN PROJECTION ==================== */
    const proj = new THREE.Vector3();
    function updatePins() {
      if (!showPins || !pinNodes.size) return;
      const cw = canvas.clientWidth;
      const ch = canvas.clientHeight;
      if (cw <= 0 || ch <= 0) return;
      const topSafe = Math.max(isMobileCanvas() ? 66 : 58, camState.insets.top + 18);
      const bottomSafe = Math.max(28, camState.insets.bottom + 24);
      const minX = 56, maxX = Math.max(56, cw - 56);
      const maxY = Math.max(topSafe + 20, ch - bottomSafe);

      // Compute projected candidates sorted by priority (due > selected > busy > idle)
      const items = [];
      for (const [id, btn] of pinNodes) {
        const a = stationAnchors.get(id);
        if (!a) { btn.style.display = 'none'; continue; }
        proj.copy(a.pin).project(cam);
        const inFrustum = proj.z > -1 && proj.z < 1 && proj.x >= -0.96 && proj.x <= 0.96 && proj.y >= -0.96 && proj.y <= 0.96;
        if (!inFrustum) {
          btn.style.display = 'none';
          continue;
        }
        const x = (proj.x * 0.5 + 0.5) * cw;
        const y = (-proj.y * 0.5 + 0.5) * ch;
        // Hide if occluded behind bottom panel instead of attaching to wrong pot
        if (y > maxY + 12 || y < topSafe - 24) {
          btn.style.display = 'none';
          continue;
        }
        const st = statuses.get(id) || 'idle';
        const basePrio = (STATUS_META[st]?.priority ?? 0) + (id === selectedId ? 10 : 0);
        items.push({ id, btn, x: clamp(x, minX, maxX), y: clamp(y, topSafe, maxY), prio: basePrio, st });
      }

      items.sort((a, b) => b.prio - a.prio);
      const placed = [];
      for (const item of items) {
        const isImportant = item.id === selectedId || item.st === 'due' || item.st === 'queued' || item.st === 'busy';
        const fullW = item.st === 'idle' ? 76 : 114;
        const fullH = 30;
        const collides = (cx, cy, w, h) => placed.some((p) =>
          Math.abs(cx - p.x) < (w + p.w) * 0.52 && Math.abs(cy - p.y) < (h + p.h) * 0.62
        );
        const compact = !isImportant && collides(item.x, item.y, fullW, fullH);
        const boxW = compact ? 22 : fullW;
        const boxH = compact ? 22 : fullH;
        // Hide crowded low-priority idle markers on small screens
        if (compact && isMobileCanvas() && collides(item.x, item.y, 26, 26)) {
          item.btn.style.display = 'none';
          continue;
        }
        item.btn.classList.toggle('is-compact', compact);
        item.btn.style.display = 'inline-flex';
        item.btn.style.transform = `translate3d(${item.x.toFixed(1)}px, ${item.y.toFixed(1)}px, 0) translate(-50%, -50%)`;
        placed.push({ x: item.x, y: item.y, w: boxW, h: boxH });
      }
    }

    /* ==================== ON-DEMAND / LOW-OVERHEAD RENDER LOOP ==================== */
    let rafId = 0;
    let disposed = false;
    let dirty = true;
    let lastTime = performance.now();
    let animClock = 0;

    function hasContinuousMotion() {
      if (camState.glide) return true;
      if (reducedMotion()) return false;
      for (const [, st] of statuses) {
        if (st === 'busy' || st === 'due' || st === 'queued') return true;
      }
      return false;
    }

    function requestRender() {
      dirty = true;
      if (!rafId && !disposed && !document.hidden) {
        rafId = requestAnimationFrame(tick);
      }
    }

    function onVisibilityChange() {
      if (!document.hidden && !disposed) requestRender();
    }
    document.addEventListener('visibilitychange', onVisibilityChange);

    function tick(now) {
      rafId = 0;
      if (disposed || !canvas.isConnected) return;
      if (document.hidden || canvas.offsetParent === null) return;

      const dt = Math.min(0.05, Math.max(0.001, (now - lastTime) / 1000));
      lastTime = now;
      animClock += dt;
      resize();

      // Advance interruptible camera glide
      if (camState.glide) {
        const g = camState.glide;
        const progress = (now - g.start) / g.duration;
        const k = easeOutCubic(progress);
        camState.yaw = g.from.yaw + (g.to.yaw - g.from.yaw) * k;
        camState.pitch = g.from.pitch + (g.to.pitch - g.from.pitch) * k;
        camState.dist = g.from.dist + (g.to.dist - g.from.dist) * k;
        camState.target.lerpVectors(g.from.target, g.to.target, k);
        if (progress >= 1) camState.glide = null;
        dirty = true;
      }

      if (view) {
        view.yaw = camState.yaw;
        view.pitch = camState.pitch;
        view.zoom = 5.25 / camState.dist;
      }

      // Position camera
      const cx = camState.target.x + camState.dist * Math.cos(camState.pitch) * Math.sin(camState.yaw);
      const cy = camState.target.y + camState.dist * Math.sin(camState.pitch);
      const cz = camState.target.z + camState.dist * Math.cos(camState.pitch) * Math.cos(camState.yaw);
      cam.position.set(cx, cy, cz);
      cam.lookAt(camState.target);

      // Conditional flame & stove glow ONLY on active heating stations
      let anyFlame = false;
      const flicker = reducedMotion() ? 1 : (0.94 + Math.sin(animClock * 11) * 0.06);
      for (const f of animatedFlames) {
        const st = statuses.get(f.id);
        const active = st === 'busy' || st === 'due' || st === 'queued';
        f.mesh.visible = active;
        if (active) {
          anyFlame = true;
          f.mesh.scale.set(flicker, flicker, 1);
        }
      }
      stoveGlow.intensity = anyFlame ? 0.55 : 0;

      // Conditional subtle indicator glow on rice cooker & oven
      for (const ind of cookwareIndicators) {
        const st = statuses.get(ind.id);
        const active = st === 'busy' || st === 'due' || st === 'queued';
        if (ind.isOven) {
          ind.mesh.material.emissive?.setHex(active ? 0x6b3816 : 0x000000);
          ind.mesh.material.emissiveIntensity = active ? 0.55 : 0;
        } else {
          ind.mesh.material.color.setHex(st === 'due' ? 0xc2552d : (active ? 0x35584a : 0x7b857f));
        }
      }

      // Subtle rising steam ONLY on active heating pots (off or static under reduced motion)
      const reduce = reducedMotion();
      for (const p of steamParticles) {
        const st = statuses.get(p.id);
        const active = (st === 'busy' || st === 'due' || st === 'queued') && !reduce;
        p.sp.visible = active;
        if (!active) continue;
        p.life += dt * 0.36;
        if (p.life >= 1) p.life -= 1;
        const h = p.life * p.maxH;
        const sway = Math.sin(animClock * 1.4 + p.phase + p.life * 3.5) * p.spread;
        p.sp.position.set(p.x + sway, p.y + h, p.z + Math.cos(animClock * 0.9 + p.phase) * 0.03);
        const sc = 0.14 + p.life * 0.34;
        p.sp.scale.set(sc, sc, 1);
        p.sp.material.opacity = Math.sin(p.life * Math.PI) * 0.28;
      }

      // Highlight halo under selected or urgent station
      const focusId = selectedId || [...statuses.entries()].find(([, s]) => s === 'due')?.[0] || '';
      const anchor = stationAnchors.get(focusId);
      if (anchor) {
        haloRing.visible = true;
        haloRing.position.set(anchor.root.x, anchor.root.y + 0.012, anchor.root.z);
        const st = statuses.get(focusId) || 'idle';
        const ringHex = st === 'due' ? 0xc2552d : (focusId === selectedId ? 0x35584a : (STATUS_META[st]?.hex ?? 0x35584a));
        haloRing.material.color.setHex(ringHex);
        const pulse = reduce ? 1 : (1 + Math.sin(animClock * 3.0) * 0.04);
        haloRing.scale.set(pulse, pulse, 1);
      } else {
        haloRing.visible = false;
      }

      if (dirty || hasContinuousMotion()) {
        renderer.render(scene, cam);
        updatePins();
        dirty = false;
      }

      if (hasContinuousMotion()) {
        rafId = requestAnimationFrame(tick);
      }
    }

    applyLighting(lightingMode);
    resize();
    requestRender();

    return {
      isFallback: false,
      setModel(items, configuration) {
        buildStations(items, configuration);
        resize();
        requestRender();
      },
      setState(next, active) {
        statuses = next instanceof Map ? next : new Map();
        selectedId = active || '';
        syncPinStyles();
        requestRender();
      },
      setLighting(mode) {
        applyLighting(mode);
      },
      setFraming(id, instant = false) {
        setFraming(id, instant);
      },
      setCameraMode(mode, instant = false) {
        setCameraMode(mode, instant);
      },
      zoomToStation,
      returnOverview,
      setViewportInsets(insets = {}) {
        const nextTop = Number(insets.top) || 0;
        const nextBottom = Number(insets.bottom) || 0;
        if (nextTop === camState.insets.top && nextBottom === camState.insets.bottom) return;
        camState.insets.top = nextTop;
        camState.insets.bottom = nextBottom;
        applyCameraProjection();
        requestRender();
      },
      changeView(yawDelta = 0, pitchDelta = 0, zoomFactor = 1) {
        cancelGlide();
        camState.yaw = clamp(camState.yaw + yawDelta, -1.28, 1.28);
        camState.pitch = clamp(camState.pitch + pitchDelta, 0.14, 1.08);
        if (zoomFactor && zoomFactor !== 1) {
          camState.dist = clamp(camState.dist / zoomFactor, 1.65, 8.8);
        }
        requestRender();
      },
      resize,
      reset() {
        camState.zoomed = false;
        camState.savedPose = null;
        const p = presetPose(cameraMode, framingId);
        startGlide({
          yaw: p.yaw,
          pitch: p.pitch,
          dist: p.dist,
          target: new THREE.Vector3(...p.target),
        }, 480);
      },
      getState() {
        return { mode: cameraMode, lighting: lightingMode, framing: framingId, zoomed: camState.zoomed, selectedId };
      },
      dispose() {
        disposed = true;
        if (rafId) cancelAnimationFrame(rafId);
        document.removeEventListener('visibilitychange', onVisibilityChange);
        ro?.disconnect();
        renderer.dispose();
      },
    };
  }

  return { create, camera, width, height, LIGHTING_PRESETS, FRAMING_PRESETS };
})();
