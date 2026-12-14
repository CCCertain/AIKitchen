'use strict';

/* 知味厨房 · 实时 WebGL PBR 3D 厨房引擎（参照答辩 PPT 暖阳实景 3D 厨房） */
const kitchenScene = (() => {
  const width = 960;
  const height = 560;

  const STATUS_META = {
    idle:     { label: '',           color: '#7d6b5a', hex: 0x9c8874 },
    ready:    { label: '可开始',      color: '#3c6e4e', hex: 0x4b8761 },
    busy:     { label: '使用中',      color: '#b54128', hex: 0xd95b38 },
    paused:   { label: '暂停',        color: '#b87624', hex: 0xd99234 },
    due:      { label: '现在检查',    color: '#c43222', hex: 0xe63b29 },
    queued:   { label: '待检查',      color: '#b87624', hex: 0xe09b3a },
    held:     { label: '同步骤占用',  color: '#6e5e50', hex: 0x8a796a },
    complete: { label: '刚完成',      color: '#3c6e4e', hex: 0x4e9468 },
  };

  const TABLEWARE_COLORS = {
    porcelain: 0xfbf7ef,
    celadon:   0x9ec0b8,
    wood:      0xc5925b,
  };

  const camera = (immersive = false) => (immersive
    ? { yaw: -0.36, pitch: 0.36, zoom: 1.0 }
    : { yaw: -0.42, pitch: 0.40, zoom: 0.96 });

  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));

  /* ==================== PROCEDURAL PBR TEXTURES ==================== */
  let sharedTextures = null;
  function getTextures() {
    if (sharedTextures || typeof THREE === 'undefined') return sharedTextures;
    function makeWood(baseHex, grainHex, planks) {
      const c = document.createElement('canvas');
      c.width = 512; c.height = 512;
      const ctx = c.getContext('2d');
      ctx.fillStyle = baseHex;
      ctx.fillRect(0, 0, 512, 512);
      for (let i = 0; i < 160; i++) {
        ctx.fillStyle = i % 2 ? 'rgba(92,54,22,0.065)' : 'rgba(255,228,178,0.055)';
        ctx.fillRect(0, (i * 29) % 512, 512, 1 + (i % 3));
      }
      ctx.strokeStyle = grainHex;
      ctx.lineWidth = 2;
      for (let p = 1; p < planks; p++) {
        const y = (p / planks) * 512;
        ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(512, y); ctx.stroke();
      }
      const tex = new THREE.CanvasTexture(c);
      tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    function makeTiles() {
      const c = document.createElement('canvas');
      c.width = 512; c.height = 512;
      const ctx = c.getContext('2d');
      ctx.fillStyle = '#ddd3c3';
      ctx.fillRect(0, 0, 512, 512);
      const rows = 8, cols = 4, w = 512 / cols, h = 512 / rows;
      for (let r = 0; r < rows; r++) {
        const ox = (r % 2) * (w / 2);
        for (let col = -1; col <= cols; col++) {
          const shade = 247 + Math.floor(Math.sin(r * 7 + col * 13) * 5);
          ctx.fillStyle = `rgb(${shade},${shade - 4},${shade - 12})`;
          ctx.fillRect(col * w + ox + 2, r * h + 2, w - 4, h - 4);
        }
      }
      const tex = new THREE.CanvasTexture(c);
      tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
      tex.repeat.set(3.2, 1.5);
      tex.encoding = THREE.sRGBEncoding;
      return tex;
    }

    function makeSteam() {
      const c = document.createElement('canvas');
      c.width = 128; c.height = 128;
      const ctx = c.getContext('2d');
      const g = ctx.createRadialGradient(64, 64, 4, 64, 64, 60);
      g.addColorStop(0, 'rgba(255,250,238,0.58)');
      g.addColorStop(0.5, 'rgba(255,244,220,0.22)');
      g.addColorStop(1, 'rgba(255,244,220,0)');
      ctx.fillStyle = g;
      ctx.fillRect(0, 0, 128, 128);
      return new THREE.CanvasTexture(c);
    }

    const floor = makeWood('#9c6e44', '#6b4728', 8);
    floor.repeat.set(3, 3);
    const counter = makeWood('#bc8852', '#82552c', 5);
    counter.repeat.set(2.2, 1);
    sharedTextures = { floor, counter, tile: makeTiles(), steam: makeSteam() };
    return sharedTextures;
  }

  /* ==================== FALLBACK 2D (ONLY IF WEBGL UNAVAILABLE) ==================== */
  function createFallback(canvas) {
    const ctx = canvas.getContext('2d');
    function draw() {
      if (!ctx) return;
      ctx.fillStyle = '#f4ece0';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = '#5c4636';
      ctx.font = '600 16px sans-serif';
      ctx.textAlign = 'center';
      ctx.fillText('当前浏览器不支持 WebGL 3D 渲染', canvas.width / 2, canvas.height / 2);
    }
    draw();
    return { setModel: draw, setState: draw, changeView() {}, resize: draw, reset() {} };
  }

  /* ==================== MAIN THREE.JS PBR CONTROLLER ==================== */
  function create(canvas, view, onSelect, immersive = false) {
    if (typeof THREE === 'undefined') return createFallback(canvas);

    let renderer;
    try {
      renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false, powerPreference: 'high-performance' });
    } catch (_) {
      return createFallback(canvas);
    }

    const tex = getTextures();
    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x281c14);
    scene.fog = new THREE.FogExp2(0x3a281c, 0.028);

    const cam = new THREE.PerspectiveCamera(40, width / height, 0.1, 60);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.18;
    renderer.outputEncoding = THREE.sRGBEncoding;

    /* ---- Sunlit Afternoon Lighting + Pendant Lamp ---- */
    scene.add(new THREE.HemisphereLight(0xfff2d8, 0x6b4b32, 0.72));

    const sun = new THREE.DirectionalLight(0xffdca0, 2.25);
    sun.position.set(7.5, 6.2, 3.2);
    sun.castShadow = true;
    sun.shadow.mapSize.set(1024, 1024);
    sun.shadow.camera.near = 1;
    sun.shadow.camera.far = 22;
    sun.shadow.camera.left = -6; sun.shadow.camera.right = 6;
    sun.shadow.camera.top = 5; sun.shadow.camera.bottom = -4;
    sun.shadow.bias = -0.0008;
    scene.add(sun);

    const lampLight = new THREE.PointLight(0xffb866, 1.35, 9.5, 1.6);
    lampLight.position.set(-1.5, 2.85, 0.55);
    lampLight.castShadow = true;
    scene.add(lampLight);

    const stoveGlow = new THREE.PointLight(0x55a8ff, 0.6, 2.6, 2);
    stoveGlow.position.set(-0.6, 1.18, -1.55);
    scene.add(stoveGlow);

    /* ---- Shared PBR Materials ---- */
    const matFloor    = new THREE.MeshStandardMaterial({ map: tex.floor, roughness: 0.50, metalness: 0.04 });
    const matCounter  = new THREE.MeshStandardMaterial({ map: tex.counter, roughness: 0.36, metalness: 0.06 });
    const matCream    = new THREE.MeshStandardMaterial({ color: 0xf0e7d6, roughness: 0.58, metalness: 0.03 });
    const matWall     = new THREE.MeshStandardMaterial({ color: 0xe9decb, roughness: 0.85 });
    const matTile     = new THREE.MeshStandardMaterial({ map: tex.tile, roughness: 0.25, metalness: 0.05 });
    const matBrass    = new THREE.MeshStandardMaterial({ color: 0xcfa156, roughness: 0.28, metalness: 0.84 });
    const matSteel    = new THREE.MeshStandardMaterial({ color: 0xc4c9cb, roughness: 0.24, metalness: 0.86 });
    const matCastIron = new THREE.MeshStandardMaterial({ color: 0x262423, roughness: 0.60, metalness: 0.48 });
    const matBamboo   = new THREE.MeshStandardMaterial({ color: 0xdab375, roughness: 0.68, metalness: 0.02 });
    const matCeramic  = new THREE.MeshStandardMaterial({ color: 0xfaf5ea, roughness: 0.18, metalness: 0.05 });
    const matGlass    = new THREE.MeshStandardMaterial({ color: 0x1e2428, roughness: 0.14, metalness: 0.32 });
    const matWoodDark = new THREE.MeshStandardMaterial({ color: 0x8a522a, roughness: 0.55 });

    const addMesh = (geo, mat, [x, y, z], cast = true, recv = true, parent = scene) => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.castShadow = cast;
      m.receiveShadow = recv;
      parent.add(m);
      return m;
    };

    /* ---- Static Architectural Sunlit Kitchen Room ---- */
    addMesh(new THREE.PlaneGeometry(11.4, 9.2), matFloor, [0, 0, 0], false, true).rotation.x = -Math.PI / 2;
    addMesh(new THREE.BoxGeometry(10.6, 4.4, 0.22), matWall, [0, 2.2, -2.35], false, true);
    addMesh(new THREE.BoxGeometry(0.22, 4.4, 8.8), matWall, [-4.3, 2.2, 0.9], false, true);
    addMesh(new THREE.PlaneGeometry(6.8, 1.45), matTile, [-0.6, 1.72, -2.22], false, true);

    // Sunlit right garden window wall
    addMesh(new THREE.BoxGeometry(0.24, 1.15, 7.6), matWall, [3.35, 0.57, 0.7], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 1.2, 7.6), matWall, [3.35, 3.85, 0.7], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 2.2, 2.2), matWall, [3.35, 2.2, -1.9], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 2.2, 2.4), matWall, [3.35, 2.2, 2.8], false, true);

    addMesh(new THREE.PlaneGeometry(3.6, 2.6), new THREE.MeshBasicMaterial({ color: 0xffeec2 }), [3.62, 2.25, 0.35], false, false).rotation.y = -Math.PI / 2;
    const foliageMat = new THREE.MeshStandardMaterial({ color: 0x5c8549, roughness: 0.9 });
    for (let i = 0; i < 6; i++) {
      addMesh(new THREE.SphereGeometry(0.45 + (i % 3) * 0.18, 12, 10), foliageMat, [3.9, 1.4 + (i % 2) * 0.5, -0.7 + i * 0.42], false, false);
    }
    const frameMat = new THREE.MeshStandardMaterial({ color: 0xf7f2e8, roughness: 0.4 });
    addMesh(new THREE.BoxGeometry(0.16, 0.08, 2.6), frameMat, [3.32, 1.15, 0.35], true, true);
    addMesh(new THREE.BoxGeometry(0.16, 0.08, 2.6), frameMat, [3.32, 3.25, 0.35], true, true);
    addMesh(new THREE.BoxGeometry(0.08, 2.1, 0.06), frameMat, [3.32, 2.2, 0.35], true, false);
    addMesh(new THREE.BoxGeometry(0.08, 0.06, 2.6), frameMat, [3.32, 2.25, 0.35], true, false);

    // Swaying sheer linen curtains
    const curtainMat = new THREE.MeshStandardMaterial({
      color: 0xfffaf0, roughness: 0.9, transparent: true, opacity: 0.62, side: THREE.DoubleSide,
    });
    const curtainL = addMesh(new THREE.PlaneGeometry(0.68, 2.35, 6, 6), curtainMat, [3.12, 2.2, -0.65], false, false);
    curtainL.rotation.y = -Math.PI / 2 + 0.14;
    const curtainR = addMesh(new THREE.PlaneGeometry(0.68, 2.35, 6, 6), curtainMat, [3.12, 2.2, 1.35], false, false);
    curtainR.rotation.y = -Math.PI / 2 - 0.14;

    // Volumetric sunbeam shaft
    const beamMat = new THREE.MeshBasicMaterial({
      color: 0xffe4a0, transparent: true, opacity: 0.08, side: THREE.DoubleSide, depthWrite: false, blending: THREE.AdditiveBlending,
    });
    const sunBeam = new THREE.Mesh(new THREE.PlaneGeometry(4.2, 2.2), beamMat);
    sunBeam.position.set(1.3, 1.95, 0.15);
    sunBeam.rotation.set(0.32, -0.38, 0.56);
    scene.add(sunBeam);

    // L-shaped cream cabinets & warm oak countertops + front oak island
    addMesh(new THREE.BoxGeometry(6.8, 0.96, 1.15), matCream, [-0.5, 0.48, -1.62]);
    addMesh(new THREE.BoxGeometry(6.95, 0.09, 1.24), matCounter, [-0.5, 1.0, -1.6]);
    addMesh(new THREE.BoxGeometry(1.12, 0.96, 3.3), matCream, [2.72, 0.48, 0.45]);
    addMesh(new THREE.BoxGeometry(1.22, 0.09, 3.4), matCounter, [2.7, 1.0, 0.45]);
    addMesh(new THREE.BoxGeometry(3.2, 0.96, 1.15), matCream, [-1.95, 0.48, 1.05]);
    addMesh(new THREE.BoxGeometry(3.34, 0.09, 1.28), matCounter, [-1.95, 1.0, 1.05]);

    for (let i = 0; i < 5; i++) {
      const cx = -3.1 + i * 1.3;
      addMesh(new THREE.BoxGeometry(1.12, 0.78, 0.04), matCream, [cx, 0.5, -1.03]);
      addMesh(new THREE.BoxGeometry(0.24, 0.035, 0.05), matBrass, [cx, 0.74, -0.99]);
    }
    // Upper cabinets + chimney range hood + brass pendant lamp
    addMesh(new THREE.BoxGeometry(1.9, 1.25, 0.62), matCream, [-2.75, 2.95, -1.92]);
    addMesh(new THREE.BoxGeometry(1.75, 1.25, 0.62), matCream, [1.55, 2.95, -1.92]);
    addMesh(new THREE.BoxGeometry(1.92, 0.24, 0.86), matCream, [-0.6, 2.48, -1.78]);
    addMesh(new THREE.BoxGeometry(1.25, 1.15, 0.64), matCream, [-0.6, 3.15, -1.90]);
    addMesh(new THREE.CylinderGeometry(0.015, 0.015, 1.1, 8), matBrass, [-1.75, 3.55, 0.85], false, false);
    addMesh(new THREE.ConeGeometry(0.26, 0.22, 20, 1, true), matBrass, [-1.75, 2.95, 0.85], true, false);
    addMesh(new THREE.SphereGeometry(0.09, 12, 12), new THREE.MeshBasicMaterial({ color: 0xffe49e }), [-1.75, 2.86, 0.85], false, false);

    // Windowsill potted herb
    addMesh(new THREE.CylinderGeometry(0.15, 0.11, 0.22, 14), new THREE.MeshStandardMaterial({ color: 0xb55d38, roughness: 0.75 }), [2.88, 1.16, 1.55]);
    const herbMat = new THREE.MeshStandardMaterial({ color: 0x4b7d42, roughness: 0.7 });
    for (let k = 0; k < 5; k++) {
      const a = (k / 5) * Math.PI * 2;
      addMesh(new THREE.SphereGeometry(0.10, 10, 8), herbMat, [2.88 + Math.cos(a) * 0.08, 1.34 + (k % 2) * 0.05, 1.55 + Math.sin(a) * 0.08]);
    }

    /* ---- Dynamic Cookware Group (rebuilt on setModel) ---- */
    const dynamicGroup = new THREE.Group();
    scene.add(dynamicGroup);

    const haloRing = new THREE.Mesh(
      new THREE.RingGeometry(0.36, 0.45, 36),
      new THREE.MeshBasicMaterial({ color: 0xffe099, side: THREE.DoubleSide, transparent: true, opacity: 0.88 })
    );
    haloRing.rotation.x = -Math.PI / 2;
    haloRing.visible = false;
    scene.add(haloRing);

    let clickTargets = [];
    let stationAnchors = new Map();
    let animatedFlames = [];
    let sizzlingGroups = [];
    let steamParticles = [];
    let statuses = new Map();
    let selectedId = '';
    let hoveredId = '';
    let currentStations = [];

    /* ---- Floating 3D-Projected HTML Pin Overlay (inside parent .kitchen-viewport) ---- */
    let pinLayer = null;
    let pinNodes = new Map();
    function ensurePinLayer() {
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
      const importantKinds = new Set(['wok', 'steamer', 'rice_cooker', 'board', 'prep', 'plate', 'oven', 'microwave', 'stockpot', 'frying_pan', 'burner']);
      for (const st of currentStations) {
        if (!stationAnchors.has(st.id)) continue;
        if (!importantKinds.has(st.kind) && !immersive) continue;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'k3d-pin';
        btn.dataset.station = st.id;
        btn.innerHTML = `<span class="k3d-pin-dot"></span><span class="k3d-pin-text">${st.id}</span>`;
        btn.addEventListener('click', (e) => {
          e.stopPropagation();
          focusStation(st.id);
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
        const isActive = id === selectedId;
        const isHot = ['busy', 'due', 'queued', 'paused'].includes(st);
        const showLabel = meta.label ? `${id} · ${meta.label}` : id;
        btn.querySelector('.k3d-pin-text').textContent = showLabel;
        btn.querySelector('.k3d-pin-dot').style.background = isActive ? '#ffe099' : meta.color;
        btn.dataset.status = st;
        btn.classList.toggle('is-active', isActive);
        btn.classList.toggle('is-hot', isHot);
        btn.classList.toggle('is-hovered', id === hoveredId);
      }
    }

    /* ---- Build Dynamic 3D Appliances & Cookware ---- */
    function buildStations(stations, equipment = {}) {
      while (dynamicGroup.children.length) dynamicGroup.remove(dynamicGroup.children[0]);
      clickTargets = [];
      stationAnchors.clear();
      animatedFlames = [];
      sizzlingGroups = [];
      steamParticles = [];
      currentStations = stations || [];

      const reg = (mesh, id) => { mesh.userData.station = id; clickTargets.push(mesh); return mesh; };
      const isInduction = equipment.stove === 'induction';
      const plateHex = TABLEWARE_COLORS[equipment.tableware] || TABLEWARE_COLORS.porcelain;
      const matPlate = new THREE.MeshStandardMaterial({ color: plateHex, roughness: 0.24, metalness: 0.05 });

      // Stove Deck (Gas vs Induction)
      const stoveMat = isInduction ? matGlass : matSteel;
      addMesh(new THREE.BoxGeometry(1.88, 0.05, 0.90), stoveMat, [-0.62, 1.06, -1.55], true, true, dynamicGroup);
      if (!isInduction) {
        for (let k = 0; k < 4; k++) {
          addMesh(new THREE.CylinderGeometry(0.036, 0.036, 0.04, 12), matCastIron, [-1.22 + k * 0.40, 1.09, -1.16], true, true, dynamicGroup);
        }
      }

      const byKind = new Map();
      for (const st of currentStations) {
        if (!byKind.has(st.kind)) byKind.set(st.kind, []);
        byKind.get(st.kind).push(st);
      }

      const flameColor = isInduction ? 0xff6238 : 0x3da8ff;
      stoveGlow.color.setHex(flameColor);

      const addSteam = (x, y, z, spread, maxH, count, id) => {
        const sMat = new THREE.SpriteMaterial({ map: tex.steam, transparent: true, opacity: 0.42, depthWrite: false });
        for (let i = 0; i < count; i++) {
          const sp = new THREE.Sprite(sMat.clone());
          const life = i / count;
          sp.position.set(x, y + life * maxH, z);
          dynamicGroup.add(sp);
          steamParticles.push({ sp, x, y, z, spread, maxH, life, phase: i * 1.37, id });
        }
      };

      // 1. Burners (up to 4)
      const burnerPos = [[-1.12, -1.56], [-0.14, -1.56], [-1.12, -1.30], [-0.14, -1.30]];
      (byKind.get('burner') || []).forEach((st, idx) => {
        const [bx, bz] = burnerPos[idx % burnerPos.length];
        const g = new THREE.Group(); g.position.set(bx, 1.10, bz); dynamicGroup.add(g);
        const ring = addMesh(new THREE.TorusGeometry(0.20, 0.02, 8, 20), matCastIron, [0, 0.01, 0], true, true, g);
        ring.rotation.x = Math.PI / 2;
        reg(ring, st.id);
        const flame = addMesh(new THREE.TorusGeometry(0.13, 0.022, 8, 20), new THREE.MeshBasicMaterial({ color: flameColor, transparent: true, opacity: 0.85 }), [0, 0.02, 0], false, false, g);
        flame.rotation.x = Math.PI / 2;
        animatedFlames.push({ mesh: flame, id: st.id });
        stationAnchors.set(st.id, { pos: new THREE.Vector3(bx + 0.32, 1.26, bz + 0.32), root: new THREE.Vector3(bx, 1.055, bz), dist: 3.1 });
      });

      // 2. Wok (Cast-iron Lathe wok + colorful food)
      const wokSlots = [[-1.12, -1.56], [-1.85, -1.56], [-0.14, -1.56], [-2.55, -1.56]];
      (byKind.get('wok') || []).forEach((st, idx) => {
        const [wx, wz] = wokSlots[idx % wokSlots.length];
        const g = new THREE.Group(); g.position.set(wx, 1.11, wz); dynamicGroup.add(g);
        const wokPts = [new THREE.Vector2(0.01, 0), new THREE.Vector2(0.16, 0.02), new THREE.Vector2(0.30, 0.11), new THREE.Vector2(0.36, 0.24)];
        const bowl = addMesh(new THREE.LatheGeometry(wokPts, 28), matCastIron.clone(), [0, 0.04, 0], true, true, g);
        bowl.material.side = THREE.DoubleSide;
        reg(bowl, st.id);
        const h1 = addMesh(new THREE.CylinderGeometry(0.024, 0.03, 0.28, 10), matWoodDark, [-0.46, 0.28, 0], true, true, g); h1.rotation.z = 1.25;
        const h2 = addMesh(new THREE.CylinderGeometry(0.024, 0.03, 0.22, 10), matWoodDark, [0.44, 0.27, 0], true, true, g); h2.rotation.z = -1.25;
        const food = new THREE.Group(); food.position.set(0, 0.12, 0); g.add(food);
        const fColors = [0x9c3218, 0xb8411f, 0xd48e2a, 0x3b7a44, 0xc94225];
        for (let f = 0; f < 14; f++) {
          const a = (f / 14) * Math.PI * 2, rad = 0.05 + (f % 3) * 0.072;
          const p = new THREE.Mesh(new THREE.DodecahedronGeometry(0.04, 0), new THREE.MeshStandardMaterial({ color: fColors[f % fColors.length], roughness: 0.28 }));
          p.position.set(Math.cos(a) * rad, (f % 2) * 0.028, Math.sin(a) * rad);
          food.add(p); reg(p, st.id);
        }
        sizzlingGroups.push({ group: food, id: st.id });
        addSteam(wx, 1.42, wz, 0.16, 1.05, 10, st.id);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(wx - 0.16, 1.82, wz - 0.08), root: new THREE.Vector3(wx, 1.055, wz), dist: 3.1 });
      });

      // 3. Steamer (Stainless pot + 2-tier bamboo basket)
      const steamerSlots = [[-0.14, -1.56], [0.68, -1.56], [-1.85, -1.56]];
      (byKind.get('steamer') || []).forEach((st, idx) => {
        const [sx, sz] = steamerSlots[idx % steamerSlots.length];
        const g = new THREE.Group(); g.position.set(sx, 1.11, sz); dynamicGroup.add(g);
        reg(addMesh(new THREE.CylinderGeometry(0.24, 0.22, 0.26, 22), matSteel, [0, 0.15, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.25, 0.25, 0.17, 22), matBamboo, [0, 0.37, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.25, 0.25, 0.17, 22), matBamboo, [0, 0.55, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.20, 0.25, 0.08, 22), matBamboo, [0, 0.68, 0], true, true, g), st.id);
        addMesh(new THREE.TorusGeometry(0.05, 0.014, 8, 16), matBamboo, [0, 0.74, 0], true, false, g);
        addSteam(sx, 1.88, sz, 0.13, 0.90, 9, st.id);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(sx, 1.98, sz), root: new THREE.Vector3(sx, 1.055, sz), dist: 3.1 });
      });

      // 4. Frying Pan & Stockpot
      (byKind.get('frying_pan') || []).forEach((st, idx) => {
        const fx = -2.25 - idx * 0.55, fz = -1.55;
        const g = new THREE.Group(); g.position.set(fx, 1.06, fz); dynamicGroup.add(g);
        reg(addMesh(new THREE.CylinderGeometry(0.25, 0.22, 0.07, 22), matCastIron, [0, 0.04, 0], true, true, g), st.id);
        const h = addMesh(new THREE.CylinderGeometry(0.02, 0.024, 0.32, 8), matWoodDark, [0.36, 0.08, 0], true, true, g);
        h.rotation.z = 1.42;
        stationAnchors.set(st.id, { pos: new THREE.Vector3(fx, 1.44, fz), root: new THREE.Vector3(fx, 1.055, fz), dist: 3.2 });
      });
      (byKind.get('stockpot') || []).forEach((st, idx) => {
        const px = 0.76 + idx * 0.55, pz = -1.56;
        const g = new THREE.Group(); g.position.set(px, 1.06, pz); dynamicGroup.add(g);
        reg(addMesh(new THREE.CylinderGeometry(0.22, 0.20, 0.32, 22), matSteel, [0, 0.17, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.23, 0.23, 0.04, 22), matBrass, [0, 0.34, 0], true, true, g), st.id);
        addSteam(px, 1.46, pz, 0.08, 0.65, 6, st.id);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(px, 1.62, pz), root: new THREE.Vector3(px, 1.055, pz), dist: 3.2 });
      });

      // 5. Rice Cooker (Cream Ceramic by Sunlit Window)
      (byKind.get('rice_cooker') || []).forEach((st, idx) => {
        const rx = 2.58, rz = -0.35 + idx * 0.68;
        const g = new THREE.Group(); g.position.set(rx, 1.05, rz); dynamicGroup.add(g);
        reg(addMesh(new THREE.CylinderGeometry(0.27, 0.25, 0.34, 24), matCeramic, [0, 0.17, 0], true, true, g), st.id);
        reg(addMesh(new THREE.CylinderGeometry(0.23, 0.27, 0.08, 24), matCeramic, [0, 0.38, 0], true, true, g), st.id);
        addMesh(new THREE.CylinderGeometry(0.05, 0.05, 0.03, 14), matSteel, [0.05, 0.43, -0.05], false, false, g);
        const led = addMesh(new THREE.BoxGeometry(0.08, 0.025, 0.02), new THREE.MeshBasicMaterial({ color: 0xffb347 }), [-0.26, 0.21, 0], false, false, g);
        led.rotation.y = Math.PI / 2;
        addSteam(rx, 1.50, rz, 0.05, 0.50, 5, st.id);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(rx, 1.66, rz), root: new THREE.Vector3(rx, 1.055, rz), dist: 3.2 });
      });

      // 6. Oven (Built-in under back counter) & Microwave (Back-left counter)
      (byKind.get('oven') || []).forEach((st, idx) => {
        const ox = -0.62 + idx * 1.15, oz = -1.02;
        const g = new THREE.Group(); g.position.set(ox, 0.48, oz); dynamicGroup.add(g);
        reg(addMesh(new THREE.BoxGeometry(0.92, 0.68, 0.08), matCastIron, [0, 0, 0], true, true, g), st.id);
        reg(addMesh(new THREE.BoxGeometry(0.72, 0.42, 0.09), new THREE.MeshStandardMaterial({ color: 0x3b2616, emissive: 0x5c2e0e, emissiveIntensity: 0.4, roughness: 0.2 }), [0, -0.04, 0.01], false, false, g), st.id);
        addMesh(new THREE.BoxGeometry(0.68, 0.035, 0.07), matBrass, [0, 0.24, 0.05], true, false, g);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(ox, 0.96, oz + 0.15), root: new THREE.Vector3(ox, 0.48, oz), dist: 3.3 });
      });
      (byKind.get('microwave') || []).forEach((st, idx) => {
        const mx = -3.15, mz = -1.58 + idx * 0.52;
        const g = new THREE.Group(); g.position.set(mx, 1.05, mz); dynamicGroup.add(g);
        reg(addMesh(new THREE.BoxGeometry(0.76, 0.44, 0.52), matCeramic, [0, 0.22, 0], true, true, g), st.id);
        reg(addMesh(new THREE.BoxGeometry(0.46, 0.30, 0.03), matGlass, [-0.08, 0.22, 0.26], false, false, g), st.id);
        addMesh(new THREE.BoxGeometry(0.03, 0.24, 0.04), matBrass, [0.22, 0.22, 0.27], false, false, g);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(mx, 1.66, mz), root: new THREE.Vector3(mx, 1.055, mz), dist: 3.3 });
      });

      // 7. Extra Countertop Appliances (air_fryer, pressure_cooker, blender, kettle)
      const extraList = [
        ...(byKind.get('air_fryer') || []),
        ...(byKind.get('pressure_cooker') || []),
        ...(byKind.get('blender') || []),
        ...(byKind.get('kettle') || []),
      ];
      extraList.forEach((st, idx) => {
        const ex = 2.58, ez = 0.52 + idx * 0.48;
        const g = new THREE.Group(); g.position.set(ex, 1.05, ez); dynamicGroup.add(g);
        const bodyColor = st.kind === 'air_fryer' ? 0x3b3430 : (st.kind === 'kettle' ? 0xd9c7ad : 0xc8ccce);
        reg(addMesh(new THREE.CylinderGeometry(0.16, 0.18, 0.34, 18), new THREE.MeshStandardMaterial({ color: bodyColor, roughness: 0.35, metalness: 0.25 }), [0, 0.17, 0], true, true, g), st.id);
        addMesh(new THREE.CylinderGeometry(0.15, 0.15, 0.04, 18), matBrass, [0, 0.35, 0], false, false, g);
        stationAnchors.set(st.id, { pos: new THREE.Vector3(ex, 1.56, ez), root: new THREE.Vector3(ex, 1.055, ez), dist: 3.2 });
      });

      // 8. Sink (back-right counter)
      const sinkStation = (byKind.get('sink') || [])[0];
      const sinkGroup = new THREE.Group(); sinkGroup.position.set(1.68, 1.05, -1.58); dynamicGroup.add(sinkGroup);
      const basin = addMesh(new THREE.BoxGeometry(0.84, 0.04, 0.62), matSteel, [0, 0.01, 0], false, true, sinkGroup);
      addMesh(new THREE.CylinderGeometry(0.022, 0.026, 0.36, 10), matBrass, [0, 0.18, -0.26], true, false, sinkGroup);
      addMesh(new THREE.TorusGeometry(0.09, 0.018, 8, 16, Math.PI), matBrass, [0, 0.36, -0.17], true, false, sinkGroup).rotation.y = Math.PI / 2;
      if (sinkStation) {
        reg(basin, sinkStation.id);
        stationAnchors.set(sinkStation.id, { pos: new THREE.Vector3(1.68, 1.54, -1.58), root: new THREE.Vector3(1.68, 1.055, -1.58), dist: 3.2 });
      }

      // 9. Cutting Board + Prep Island (`board` & `备菜台`)
      const boardStation = (byKind.get('board') || [])[0];
      const prepStation = (byKind.get('prep') || [])[0];
      const boardTargetId = boardStation?.id || prepStation?.id || '备菜台';
      const boardGroup = new THREE.Group(); boardGroup.position.set(-2.52, 1.05, 1.02); dynamicGroup.add(boardGroup);
      const boardMesh = addMesh(new THREE.BoxGeometry(0.92, 0.06, 0.62), new THREE.MeshStandardMaterial({ color: 0xc9935b, roughness: 0.48 }), [0, 0.03, 0], true, true, boardGroup);
      reg(boardMesh, boardTargetId);
      const blade = addMesh(new THREE.BoxGeometry(0.32, 0.012, 0.09), matSteel, [0.22, 0.075, 0.14], true, false, boardGroup); blade.rotation.y = -0.35;
      reg(blade, boardTargetId);
      const handle = addMesh(new THREE.BoxGeometry(0.16, 0.028, 0.04), matCastIron, [0.42, 0.08, 0.21], true, false, boardGroup); handle.rotation.y = -0.35;
      const greenMat = new THREE.MeshStandardMaterial({ color: 0x3b7d42, roughness: 0.6 });
      for (let s = 0; s < 3; s++) {
        const stalk = addMesh(new THREE.CylinderGeometry(0.014, 0.018, 0.40, 8), greenMat, [-0.14, 0.075, -0.14 + s * 0.045], true, false, boardGroup);
        stalk.rotation.z = Math.PI / 2; stalk.rotation.y = 0.12;
      }
      for (let v = 0; v < 8; v++) {
        addMesh(new THREE.BoxGeometry(0.048, 0.04, 0.048), new THREE.MeshStandardMaterial({ color: v % 2 ? 0xd94826 : 0xeda726, roughness: 0.45 }),
          [-0.18 + (v % 4) * 0.08, 0.08, 0.04 + Math.floor(v / 4) * 0.08], true, false, boardGroup);
      }
      if (boardStation) stationAnchors.set(boardStation.id, { pos: new THREE.Vector3(-2.72, 1.56, 0.86), root: new THREE.Vector3(-2.52, 1.055, 1.02), dist: 3.1 });
      if (prepStation) stationAnchors.set(prepStation.id, { pos: new THREE.Vector3(-1.98, 1.24, 1.38), root: new THREE.Vector3(-2.35, 1.055, 1.05), dist: 3.3 });

      // 10. Serving Counter / Tableware (`出餐台` + `prep_bowl`)
      const plateStation = (byKind.get('plate') || [])[0];
      const bowlStation = (byKind.get('prep_bowl') || [])[0];
      const plateGroup = new THREE.Group(); plateGroup.position.set(-1.12, 1.05, 1.04); dynamicGroup.add(plateGroup);
      const tray = addMesh(new THREE.BoxGeometry(0.84, 0.04, 0.56), new THREE.MeshStandardMaterial({ color: 0x8f5b34, roughness: 0.52 }), [0, 0.02, 0], true, true, plateGroup);
      const p1 = addMesh(new THREE.CylinderGeometry(0.18, 0.14, 0.045, 22), matPlate, [-0.20, 0.06, -0.02], true, true, plateGroup);
      const p2 = addMesh(new THREE.CylinderGeometry(0.16, 0.12, 0.045, 22), matPlate, [0.18, 0.06, 0.04], true, true, plateGroup);
      const b1 = addMesh(new THREE.CylinderGeometry(0.10, 0.07, 0.08, 18), matPlate, [0.16, 0.08, -0.17], true, true, plateGroup);
      if (plateStation) {
        reg(tray, plateStation.id); reg(p1, plateStation.id); reg(p2, plateStation.id);
        stationAnchors.set(plateStation.id, { pos: new THREE.Vector3(-1.12, 1.44, 1.04), root: new THREE.Vector3(-1.12, 1.055, 1.04), dist: 3.1 });
      }
      if (bowlStation) {
        reg(b1, bowlStation.id);
        stationAnchors.set(bowlStation.id, { pos: new THREE.Vector3(-0.96, 1.38, 0.87), root: new THREE.Vector3(-0.96, 1.055, 0.87), dist: 3.0 });
      }

      rebuildPins();
    }

    /* ---- Orbit & Smooth Game-Camera Controls ---- */
    const baseTarget = new THREE.Vector3(-0.20, 1.28, -0.38);
    const baseDist = immersive ? 6.85 : 6.65;
    const camState = {
      yaw: view?.yaw ?? camera(immersive).yaw,
      pitch: view?.pitch ?? camera(immersive).pitch,
      dist: baseDist / (view?.zoom || 1),
      target: baseTarget.clone(),
      goalYaw: view?.yaw ?? camera(immersive).yaw,
      goalPitch: view?.pitch ?? camera(immersive).pitch,
      goalDist: baseDist / (view?.zoom || 1),
      goalTarget: baseTarget.clone(),
    };

    function focusStation(id) {
      const anchor = stationAnchors.get(id);
      if (!anchor) return;
      camState.goalTarget.set(anchor.root.x, Math.max(1.12, anchor.root.y + 0.22), anchor.root.z);
      camState.goalDist = Math.min(camState.goalDist, anchor.dist + 0.55);
    }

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

    canvas.addEventListener('pointerdown', (e) => {
      if (e.button !== 0) return;
      moved = activePointers.size > 0;
      activePointers.set(e.pointerId, { startX: e.clientX, startY: e.clientY, x: e.clientX, y: e.clientY });
      canvas.setPointerCapture(e.pointerId);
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
      const other = [...activePointers].find(([id]) => id !== e.pointerId)?.[1];
      if (other) {
        const oldD = Math.hypot(pt.x - other.x, pt.y - other.y);
        const newD = Math.hypot(e.clientX - other.x, e.clientY - other.y);
        if (oldD > 4) camState.goalDist = clamp(camState.goalDist * (oldD / Math.max(4, newD)), 2.4, 8.6);
      } else {
        const dx = e.clientX - pt.x, dy = e.clientY - pt.y;
        if (Math.hypot(e.clientX - pt.startX, e.clientY - pt.startY) > 5) moved = true;
        camState.goalYaw -= dx * 0.0072;
        camState.goalPitch = clamp(camState.goalPitch + dy * 0.0056, 0.16, 1.15);
      }
      pt.x = e.clientX; pt.y = e.clientY;
    });
    canvas.addEventListener('pointerup', (e) => {
      if (!activePointers.delete(e.pointerId) || moved) return;
      const st = hitStation(e.clientX, e.clientY);
      if (st) {
        focusStation(st);
        onSelect?.(st);
      }
    });
    for (const ev of ['pointercancel', 'lostpointercapture']) {
      canvas.addEventListener(ev, (e) => activePointers.delete(e.pointerId));
    }
    canvas.addEventListener('wheel', (e) => {
      e.preventDefault();
      camState.goalDist = clamp(camState.goalDist + e.deltaY * 0.0032, 2.4, 8.6);
    }, { passive: false });

    /* ---- Resize & Animation Loop ---- */
    let lastW = 0, lastH = 0;
    function resize() {
      const host = canvas.parentElement;
      const w = Math.max(280, Math.round((immersive ? host?.clientWidth : canvas.clientWidth) || width));
      const h = Math.max(220, Math.round((immersive ? host?.clientHeight : canvas.clientHeight) || height));
      if (w === lastW && h === lastH) return;
      lastW = w; lastH = h;
      cam.aspect = w / h;
      cam.updateProjectionMatrix();
      renderer.setSize(w, h, false);
    }

    const ro = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(() => resize()) : null;
    if (ro) ro.observe(canvas);

    let t = 0;
    const proj = new THREE.Vector3();
    function tick() {
      if (!canvas.isConnected) {
        setTimeout(() => { if (canvas.isConnected) requestAnimationFrame(tick); }, 400);
        return;
      }
      requestAnimationFrame(tick);
      if (canvas.offsetParent === null) return;
      resize();
      t += 0.016;

      camState.yaw += (camState.goalYaw - camState.yaw) * 0.095;
      camState.pitch += (camState.goalPitch - camState.pitch) * 0.095;
      camState.dist += (camState.goalDist - camState.dist) * 0.095;
      camState.target.lerp(camState.goalTarget, 0.095);

      if (view) {
        view.yaw = camState.yaw;
        view.pitch = camState.pitch;
        view.zoom = baseDist / camState.dist;
      }

      const cx = camState.target.x + camState.dist * Math.cos(camState.pitch) * Math.sin(camState.yaw);
      const cy = camState.target.y + camState.dist * Math.sin(camState.pitch);
      const cz = camState.target.z + camState.dist * Math.cos(camState.pitch) * Math.cos(camState.yaw);
      cam.position.set(cx, cy, cz);
      cam.lookAt(camState.target);

      // Gentle ambient life: curtains sway, sunbeam breathes, flames flicker
      curtainL.rotation.y = -Math.PI / 2 + 0.14 + Math.sin(t * 1.1) * 0.045;
      curtainR.rotation.y = -Math.PI / 2 - 0.14 - Math.sin(t * 1.1 + 1) * 0.045;
      beamMat.opacity = 0.068 + Math.sin(t * 0.8) * 0.022;

      const flicker = 0.88 + Math.sin(t * 14) * 0.14;
      for (const f of animatedFlames) {
        const st = statuses.get(f.id);
        const active = !immersive || ['busy', 'due', 'queued'].includes(st);
        f.mesh.visible = active;
        if (active) f.mesh.scale.set(flicker, flicker, 1);
      }
      for (const s of sizzlingGroups) {
        const active = !immersive || ['busy', 'due'].includes(statuses.get(s.id));
        s.group.position.y = 0.12 + (active ? Math.abs(Math.sin(t * 4.5)) * 0.016 : 0);
      }

      // Highlight halo under selected or urgent station
      const focusId = selectedId || [...statuses.entries()].find(([, s]) => s === 'due')?.[0] || '';
      const anchor = stationAnchors.get(focusId);
      if (anchor) {
        haloRing.visible = true;
        haloRing.position.set(anchor.root.x, anchor.root.y + 0.01, anchor.root.z);
        const meta = STATUS_META[statuses.get(focusId)] || STATUS_META.idle;
        haloRing.material.color.setHex(focusId === selectedId ? 0xffe099 : meta.hex);
        const s = 1 + Math.sin(t * 3.8) * 0.09;
        haloRing.scale.set(s, s, 1);
      } else {
        haloRing.visible = false;
      }

      // 3D volumetric rising steam
      for (const p of steamParticles) {
        const active = !immersive || ['busy', 'due', 'queued'].includes(statuses.get(p.id));
        p.sp.visible = active;
        if (!active) continue;
        p.life += 0.0075;
        if (p.life >= 1) p.life = 0;
        const h = p.life * p.maxH;
        const sway = Math.sin(t * 1.8 + p.phase + p.life * 4) * p.spread;
        p.sp.position.set(p.x + sway - p.life * 0.10, p.y + h, p.z + Math.cos(t + p.phase) * 0.05);
        const sc = 0.20 + p.life * 0.52;
        p.sp.scale.set(sc, sc, 1);
        p.sp.material.opacity = Math.sin(p.life * Math.PI) * 0.38;
      }

      // Project floating HTML pins (clamped neatly inside viewport so edges never clip)
      const cw = canvas.clientWidth, ch = canvas.clientHeight;
      if (cw > 0 && ch > 0) {
        for (const [id, btn] of pinNodes) {
          const a = stationAnchors.get(id);
          if (!a) { btn.style.display = 'none'; continue; }
          proj.copy(a.pos).project(cam);
          const visible = proj.z < 1 && proj.x >= -1.02 && proj.x <= 1.02 && proj.y >= -1.02 && proj.y <= 1.02;
          btn.style.display = visible ? 'inline-flex' : 'none';
          if (visible) {
            const rawX = (proj.x * 0.5 + 0.5) * cw;
            const rawY = (-proj.y * 0.5 + 0.5) * ch;
            btn.style.left = clamp(rawX, 62, Math.max(62, cw - 62)).toFixed(1) + 'px';
            btn.style.top = clamp(rawY, 44, Math.max(44, ch - 28)).toFixed(1) + 'px';
          }
        }
      }

      renderer.render(scene, cam);
    }
    requestAnimationFrame(tick);

    return {
      setModel(items, configuration) {
        buildStations(items, configuration);
        resize();
      },
      setState(next, active) {
        statuses = next instanceof Map ? next : new Map();
        const changed = active && active !== selectedId;
        selectedId = active || '';
        if (changed) focusStation(selectedId);
        syncPinStyles();
      },
      changeView(yawDelta = 0, pitchDelta = 0, zoomFactor = 1) {
        camState.goalYaw += yawDelta;
        camState.goalPitch = clamp(camState.goalPitch + pitchDelta, 0.16, 1.15);
        if (zoomFactor && zoomFactor !== 1) {
          camState.goalDist = clamp(camState.goalDist / zoomFactor, 2.4, 8.6);
        }
      },
      resize,
      reset() {
        const def = camera(immersive);
        camState.goalYaw = def.yaw;
        camState.goalPitch = def.pitch;
        camState.goalDist = baseDist / (def.zoom || 1);
        camState.goalTarget.copy(baseTarget);
      },
    };
  }

  return { create, camera, width, height };
})();
