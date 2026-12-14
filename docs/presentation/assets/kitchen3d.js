/* Real-Time Interactive WebGL 3D Kitchen Engine (Three.js PBR + Shadows + Volumetric Steam + Orbit/Fly-To Camera) */
window.ZhiweiKitchen3D = (() => {
  'use strict';

  function makeWoodTex(baseHex, grainHex, planks = 6) {
    const c = document.createElement('canvas');
    c.width = 512; c.height = 512;
    const ctx = c.getContext('2d');
    ctx.fillStyle = baseHex;
    ctx.fillRect(0, 0, 512, 512);
    for (let i = 0; i < 180; i++) {
      ctx.fillStyle = i % 2 ? 'rgba(92,54,22,0.06)' : 'rgba(255,228,178,0.05)';
      ctx.fillRect(0, Math.random() * 512, 512, 1 + Math.random() * 3);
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

  function makeTileTex() {
    const c = document.createElement('canvas');
    c.width = 512; c.height = 512;
    const ctx = c.getContext('2d');
    ctx.fillStyle = '#ddd4c4';
    ctx.fillRect(0, 0, 512, 512);
    const rows = 8, cols = 4, w = 512 / cols, h = 512 / rows;
    for (let r = 0; r < rows; r++) {
      const ox = (r % 2) * (w / 2);
      for (let col = -1; col <= cols; col++) {
        const shade = 247 + Math.floor(Math.sin(r * 7 + col * 13) * 5);
        ctx.fillStyle = `rgb(${shade}, ${shade - 4}, ${shade - 12})`;
        ctx.fillRect(col * w + ox + 2, r * h + 2, w - 4, h - 4);
      }
    }
    const tex = new THREE.CanvasTexture(c);
    tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
    tex.repeat.set(3.2, 1.5);
    tex.encoding = THREE.sRGBEncoding;
    return tex;
  }

  function makeSteamSpriteTex() {
    const c = document.createElement('canvas');
    c.width = 128; c.height = 128;
    const ctx = c.getContext('2d');
    const g = ctx.createRadialGradient(64, 64, 4, 64, 64, 60);
    g.addColorStop(0, 'rgba(255,250,238,0.55)');
    g.addColorStop(0.5, 'rgba(255,244,220,0.22)');
    g.addColorStop(1, 'rgba(255,244,220,0)');
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, 128, 128);
    return new THREE.CanvasTexture(c);
  }

  function create(container, onSelect) {
    if (typeof THREE === 'undefined') return null;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x281c14);
    scene.fog = new THREE.FogExp2(0x3a281c, 0.032);

    const width = container.clientWidth || 680;
    const height = container.clientHeight || 430;
    const camera = new THREE.PerspectiveCamera(40, width / height, 0.1, 60);

    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false, powerPreference: 'high-performance' });
    renderer.setSize(width, height);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.18;
    renderer.outputEncoding = THREE.sRGBEncoding;
    container.prepend(renderer.domElement);

    /* ==================== LIGHTING (Golden Afternoon Sunlight + Warm Interior Lamps) ==================== */
    const hemi = new THREE.HemisphereLight(0xfff1d6, 0x6b4b32, 0.68);
    scene.add(hemi);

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

    const lampLight1 = new THREE.PointLight(0xffb866, 1.35, 9, 1.6);
    lampLight1.position.set(-1.1, 2.85, 0.4);
    lampLight1.castShadow = true;
    scene.add(lampLight1);

    const stoveGlow = new THREE.PointLight(0x55a8ff, 0.65, 2.4, 2);
    stoveGlow.position.set(-0.55, 1.15, -1.25);
    scene.add(stoveGlow);

    /* ==================== PBR MATERIALS ==================== */
    const oakFloorTex = makeWoodTex('#9c6e44', '#6b4728', 8);
    oakFloorTex.repeat.set(3, 3);
    const oakCounterTex = makeWoodTex('#b8834f', '#82552c', 5);
    oakCounterTex.repeat.set(2.2, 1);
    const tileTex = makeTileTex();

    const matFloor = new THREE.MeshStandardMaterial({ map: oakFloorTex, roughness: 0.52, metalness: 0.04 });
    const matCounter = new THREE.MeshStandardMaterial({ map: oakCounterTex, roughness: 0.36, metalness: 0.06 });
    const matCream = new THREE.MeshStandardMaterial({ color: 0xf0e7d6, roughness: 0.58, metalness: 0.03 });
    const matWall = new THREE.MeshStandardMaterial({ color: 0xe9decb, roughness: 0.85 });
    const matTile = new THREE.MeshStandardMaterial({ map: tileTex, roughness: 0.25, metalness: 0.05 });
    const matBrass = new THREE.MeshStandardMaterial({ color: 0xcfa156, roughness: 0.28, metalness: 0.84 });
    const matSteel = new THREE.MeshStandardMaterial({ color: 0xc2c7c9, roughness: 0.24, metalness: 0.88 });
    const matCastIron = new THREE.MeshStandardMaterial({ color: 0x242221, roughness: 0.62, metalness: 0.48 });
    const matBamboo = new THREE.MeshStandardMaterial({ color: 0xdab375, roughness: 0.68, metalness: 0.02 });
    const matCeramic = new THREE.MeshStandardMaterial({ color: 0xfaf5ea, roughness: 0.18, metalness: 0.05 });

    const addMesh = (geo, mat, [x, y, z], cast = true, recv = true, parent = scene) => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.castShadow = cast;
      m.receiveShadow = recv;
      parent.add(m);
      return m;
    };

    /* ==================== ARCHITECTURAL ROOM ==================== */
    addMesh(new THREE.PlaneGeometry(11, 9), matFloor, [0, 0, 0], false, true).rotation.x = -Math.PI / 2;
    addMesh(new THREE.BoxGeometry(10.4, 4.4, 0.22), matWall, [0, 2.2, -2.35], false, true);
    addMesh(new THREE.BoxGeometry(0.22, 4.4, 8.6), matWall, [-4.3, 2.2, 0.9], false, true);
    // Subway tile backsplash
    addMesh(new THREE.PlaneGeometry(6.8, 1.45), matTile, [-0.6, 1.72, -2.22], false, true);

    // Right sunlit garden window wall (built around window opening)
    addMesh(new THREE.BoxGeometry(0.24, 1.15, 7.6), matWall, [3.35, 0.57, 0.7], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 1.2, 7.6), matWall, [3.35, 3.85, 0.7], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 2.2, 2.2), matWall, [3.35, 2.2, -1.9], false, true);
    addMesh(new THREE.BoxGeometry(0.24, 2.2, 2.4), matWall, [3.35, 2.2, 2.8], false, true);

    // Glowing sunlit sky + lush greenery outside the window
    const skyMat = new THREE.MeshBasicMaterial({ color: 0xffeec2 });
    addMesh(new THREE.PlaneGeometry(3.6, 2.6), skyMat, [3.62, 2.25, 0.35], false, false).rotation.y = -Math.PI / 2;
    const foliageMat = new THREE.MeshStandardMaterial({ color: 0x5c8549, roughness: 0.9 });
    for (let i = 0; i < 6; i++) {
      addMesh(new THREE.SphereGeometry(0.45 + (i % 3) * 0.18, 12, 10), foliageMat, [3.9, 1.4 + (i % 2) * 0.5, -0.7 + i * 0.42], false, false);
    }
    // Window frame & mullions
    const frameMat = new THREE.MeshStandardMaterial({ color: 0xf7f2e8, roughness: 0.4 });
    addMesh(new THREE.BoxGeometry(0.16, 0.08, 2.6), frameMat, [3.32, 1.15, 0.35], true, true);
    addMesh(new THREE.BoxGeometry(0.16, 0.08, 2.6), frameMat, [3.32, 3.25, 0.35], true, true);
    addMesh(new THREE.BoxGeometry(0.08, 2.1, 0.06), frameMat, [3.32, 2.2, 0.35], true, false);
    addMesh(new THREE.BoxGeometry(0.08, 0.06, 2.6), frameMat, [3.32, 2.25, 0.35], true, false);

    // Sheer linen curtains gently swaying
    const curtainMat = new THREE.MeshStandardMaterial({
      color: 0xfffaf0, roughness: 0.9, transparent: true, opacity: 0.62, side: THREE.DoubleSide,
    });
    const curtainL = addMesh(new THREE.PlaneGeometry(0.68, 2.35, 6, 6), curtainMat, [3.12, 2.2, -0.65], false, false);
    curtainL.rotation.y = -Math.PI / 2 + 0.14;
    const curtainR = addMesh(new THREE.PlaneGeometry(0.68, 2.35, 6, 6), curtainMat, [3.12, 2.2, 1.35], false, false);
    curtainR.rotation.y = -Math.PI / 2 - 0.14;

    // Volumetric 3D Sunbeam Light Shafts streaming through the window
    const beamMat = new THREE.MeshBasicMaterial({
      color: 0xffe4a0, transparent: true, opacity: 0.085, side: THREE.DoubleSide, depthWrite: false, blending: THREE.AdditiveBlending,
    });
    const sunBeam1 = new THREE.Mesh(new THREE.PlaneGeometry(4.2, 2.2), beamMat);
    sunBeam1.position.set(1.3, 1.95, 0.15);
    sunBeam1.rotation.set(0.32, -0.38, 0.56);
    scene.add(sunBeam1);

    /* ==================== L-SHAPED CABINETS, OAK COUNTERS & RANGE HOOD ==================== */
    // Back counter base & oak top
    addMesh(new THREE.BoxGeometry(6.8, 0.96, 1.15), matCream, [-0.5, 0.48, -1.62]);
    addMesh(new THREE.BoxGeometry(6.95, 0.09, 1.24), matCounter, [-0.5, 1.0, -1.6]);
    // Right counter under window
    addMesh(new THREE.BoxGeometry(1.12, 0.96, 3.2), matCream, [2.72, 0.48, 0.45]);
    addMesh(new THREE.BoxGeometry(1.22, 0.09, 3.3), matCounter, [2.7, 1.0, 0.45]);
    // Front-left oak prep island
    addMesh(new THREE.BoxGeometry(2.35, 0.96, 1.15), matCream, [-2.45, 0.48, 1.05]);
    addMesh(new THREE.BoxGeometry(2.48, 0.09, 1.28), matCounter, [-2.45, 1.0, 1.05]);

    // Shaker cabinet doors + brass handles on back cabinets
    for (let i = 0; i < 5; i++) {
      const cx = -3.1 + i * 1.3;
      addMesh(new THREE.BoxGeometry(1.12, 0.78, 0.04), matCream, [cx, 0.5, -1.03]);
      addMesh(new THREE.BoxGeometry(0.24, 0.035, 0.05), matBrass, [cx, 0.74, -0.99]);
    }
    // Upper wall cabinets & sculpted range hood
    addMesh(new THREE.BoxGeometry(1.9, 1.25, 0.62), matCream, [-2.75, 2.95, -1.92]);
    addMesh(new THREE.BoxGeometry(1.75, 1.25, 0.62), matCream, [1.55, 2.95, -1.92]);
    // Chimney Range Hood above stove
    addMesh(new THREE.BoxGeometry(1.92, 0.24, 0.86), matCream, [-0.6, 2.48, -1.78]);
    addMesh(new THREE.BoxGeometry(1.25, 1.15, 0.64), matCream, [-0.6, 3.15, -1.90]);
    // Warm hanging pendant lamp
    addMesh(new THREE.CylinderGeometry(0.015, 0.015, 1.1, 8), matBrass, [-1.8, 3.55, 0.85], false, false);
    addMesh(new THREE.ConeGeometry(0.26, 0.22, 20, 1, true), matBrass, [-1.8, 2.95, 0.85], true, false);
    addMesh(new THREE.SphereGeometry(0.09, 12, 12), new THREE.MeshBasicMaterial({ color: 0xffe49e }), [-1.8, 2.86, 0.85], false, false);

    // Potted herb on windowsill
    addMesh(new THREE.CylinderGeometry(0.16, 0.12, 0.24, 14), new THREE.MeshStandardMaterial({ color: 0xb55d38, roughness: 0.75 }), [2.88, 1.16, 0.95]);
    const herbMat = new THREE.MeshStandardMaterial({ color: 0x4b7d42, roughness: 0.7 });
    for (let k = 0; k < 5; k++) {
      const a = (k / 5) * Math.PI * 2;
      addMesh(new THREE.SphereGeometry(0.11, 10, 8), herbMat, [2.88 + Math.cos(a) * 0.09, 1.35 + (k % 2) * 0.06, 0.95 + Math.sin(a) * 0.09]);
    }

    /* ==================== INTERACTIVE 3D COOKWARE STATIONS ==================== */
    const interactiveRoots = {};
    const clickTargets = [];
    const registerClickable = (mesh, id) => { mesh.userData.station = id; clickTargets.push(mesh); };

    // Gas Stove Deck (shared under Wok & Steamer)
    addMesh(new THREE.BoxGeometry(1.75, 0.05, 0.88), matSteel, [-0.6, 1.06, -1.55]);
    for (let k = 0; k < 4; k++) {
      addMesh(new THREE.CylinderGeometry(0.038, 0.038, 0.04, 12), matCastIron, [-1.15 + k * 0.36, 1.09, -1.16]);
    }

    /* 1. WOK STATION (Cast-Iron Wok + Glowing Blue Flame + Colorful Stir-Fry) */
    const wokGroup = new THREE.Group();
    wokGroup.position.set(-1.02, 1.11, -1.55);
    scene.add(wokGroup);
    interactiveRoots.wok = wokGroup;
    // Grate & Animated Blue Flame Ring
    addMesh(new THREE.TorusGeometry(0.22, 0.022, 8, 20), matCastIron, [0, 0.02, 0], true, true, wokGroup).rotation.x = Math.PI / 2;
    const flameMat = new THREE.MeshBasicMaterial({ color: 0x3da8ff, transparent: true, opacity: 0.9 });
    const flameWok = addMesh(new THREE.TorusGeometry(0.14, 0.026, 8, 20), flameMat, [0, 0.03, 0], false, false, wokGroup);
    flameWok.rotation.x = Math.PI / 2;
    // LatheGeometry concave wok bowl
    const wokPts = [
      new THREE.Vector2(0.01, 0), new THREE.Vector2(0.16, 0.02),
      new THREE.Vector2(0.30, 0.11), new THREE.Vector2(0.36, 0.24),
    ];
    const wokBowl = addMesh(new THREE.LatheGeometry(wokPts, 28), matCastIron, [0, 0.04, 0], true, true, wokGroup);
    wokBowl.material = matCastIron.clone(); wokBowl.material.side = THREE.DoubleSide;
    registerClickable(wokBowl, 'wok');
    // Dual wood handles
    const hMat = new THREE.MeshStandardMaterial({ color: 0x8a522a, roughness: 0.55 });
    const wh1 = addMesh(new THREE.CylinderGeometry(0.024, 0.03, 0.28, 10), hMat, [-0.46, 0.28, 0], true, true, wokGroup);
    wh1.rotation.z = 1.25;
    const wh2 = addMesh(new THREE.CylinderGeometry(0.024, 0.03, 0.22, 10), hMat, [0.44, 0.27, 0], true, true, wokGroup);
    wh2.rotation.z = -1.25;
    // Colorful braised ribs & pepper pieces inside wok
    const foodGroup = new THREE.Group();
    foodGroup.position.set(0, 0.12, 0);
    wokGroup.add(foodGroup);
    const foodColors = [0x9c3218, 0xb8411f, 0xd48e2a, 0x3b7a44, 0xc94225];
    for (let f = 0; f < 16; f++) {
      const a = (f / 16) * Math.PI * 2;
      const rad = 0.05 + (f % 3) * 0.075;
      const piece = new THREE.Mesh(
        new THREE.DodecahedronGeometry(0.042, 0),
        new THREE.MeshStandardMaterial({ color: foodColors[f % foodColors.length], roughness: 0.28 })
      );
      piece.position.set(Math.cos(a) * rad, (f % 2) * 0.03, Math.sin(a) * rad);
      foodGroup.add(piece);
      registerClickable(piece, 'wok');
    }

    /* 2. STEAMER STATION (Stainless Stockpot + 2-Tier Bamboo Steamer Basket) */
    const steamerGroup = new THREE.Group();
    steamerGroup.position.set(-0.14, 1.11, -1.55);
    scene.add(steamerGroup);
    interactiveRoots.steamer = steamerGroup;
    const flameSteamer = addMesh(new THREE.TorusGeometry(0.13, 0.024, 8, 20), flameMat.clone(), [0, 0.03, 0], false, false, steamerGroup);
    flameSteamer.rotation.x = Math.PI / 2;
    const potBase = addMesh(new THREE.CylinderGeometry(0.24, 0.22, 0.28, 24), matSteel, [0, 0.17, 0], true, true, steamerGroup);
    registerClickable(potBase, 'steamer');
    const tier1 = addMesh(new THREE.CylinderGeometry(0.25, 0.25, 0.18, 24), matBamboo, [0, 0.40, 0], true, true, steamerGroup);
    const tier2 = addMesh(new THREE.CylinderGeometry(0.25, 0.25, 0.18, 24), matBamboo, [0, 0.59, 0], true, true, steamerGroup);
    const lid = addMesh(new THREE.CylinderGeometry(0.21, 0.26, 0.09, 24), matBamboo, [0, 0.72, 0], true, true, steamerGroup);
    addMesh(new THREE.TorusGeometry(0.254, 0.012, 8, 24), new THREE.MeshStandardMaterial({ color: 0xa47c44, roughness: 0.7 }), [0, 0.49, 0], false, false, steamerGroup).rotation.x = Math.PI / 2;
    addMesh(new THREE.TorusGeometry(0.05, 0.014, 8, 16), matBamboo, [0, 0.78, 0], true, false, steamerGroup);
    registerClickable(tier1, 'steamer'); registerClickable(tier2, 'steamer'); registerClickable(lid, 'steamer');

    /* 3. RICE COOKER STATION (Modern Cream Ceramic Cooker by Sunlit Window) */
    const riceGroup = new THREE.Group();
    riceGroup.position.set(2.55, 1.05, -0.25);
    scene.add(riceGroup);
    interactiveRoots.rice_cooker = riceGroup;
    const rcBody = addMesh(new THREE.CylinderGeometry(0.28, 0.26, 0.36, 24), matCeramic, [0, 0.18, 0], true, true, riceGroup);
    const rcLid = addMesh(new THREE.CylinderGeometry(0.24, 0.28, 0.08, 24), matCeramic, [0, 0.40, 0], true, true, riceGroup);
    addMesh(new THREE.CylinderGeometry(0.055, 0.055, 0.03, 14), matSteel, [0.06, 0.45, -0.05], false, false, riceGroup);
    const ledMat = new THREE.MeshBasicMaterial({ color: 0xffb347 });
    const rcLed = addMesh(new THREE.BoxGeometry(0.08, 0.025, 0.02), ledMat, [-0.27, 0.22, 0], false, false, riceGroup);
    rcLed.rotation.y = Math.PI / 2;
    registerClickable(rcBody, 'rice_cooker'); registerClickable(rcLid, 'rice_cooker');

    /* 4. CUTTING BOARD STATION (Oak Island Prep Board + Chef Knife + Fresh Veggies) */
    const boardGroup = new THREE.Group();
    boardGroup.position.set(-2.25, 1.05, 0.98);
    scene.add(boardGroup);
    interactiveRoots.board = boardGroup;
    const boardMesh = addMesh(new THREE.BoxGeometry(0.92, 0.06, 0.62), new THREE.MeshStandardMaterial({ color: 0xc9935b, roughness: 0.48 }), [0, 0.03, 0], true, true, boardGroup);
    registerClickable(boardMesh, 'board');
    // Chef Knife
    const knifeBlade = addMesh(new THREE.BoxGeometry(0.32, 0.012, 0.09), matSteel, [0.22, 0.075, 0.14], true, false, boardGroup);
    knifeBlade.rotation.y = -0.35;
    const knifeHandle = addMesh(new THREE.BoxGeometry(0.16, 0.028, 0.04), matCastIron, [0.42, 0.08, 0.21], true, false, boardGroup);
    knifeHandle.rotation.y = -0.35;
    // Green scallions & diced veggies
    const greenMat = new THREE.MeshStandardMaterial({ color: 0x3b7d42, roughness: 0.6 });
    for (let s = 0; s < 3; s++) {
      const stalk = addMesh(new THREE.CylinderGeometry(0.014, 0.018, 0.42, 8), greenMat, [-0.14, 0.075, -0.14 + s * 0.045], true, false, boardGroup);
      stalk.rotation.z = Math.PI / 2; stalk.rotation.y = 0.12;
    }
    for (let v = 0; v < 8; v++) {
      addMesh(new THREE.BoxGeometry(0.05, 0.04, 0.05),
        new THREE.MeshStandardMaterial({ color: v % 2 ? 0xd94826 : 0xeda726, roughness: 0.45 }),
        [-0.18 + (v % 4) * 0.08, 0.08, 0.04 + Math.floor(v / 4) * 0.08], true, false, boardGroup);
    }
    registerClickable(knifeBlade, 'board');

    /* ==================== SELECTION HALO RING ==================== */
    const haloRing = new THREE.Mesh(
      new THREE.RingGeometry(0.38, 0.46, 36),
      new THREE.MeshBasicMaterial({ color: 0xffe099, side: THREE.DoubleSide, transparent: true, opacity: 0.85 })
    );
    haloRing.rotation.x = -Math.PI / 2;
    scene.add(haloRing);

    /* ==================== 3D VOLUMETRIC STEAM PARTICLES ==================== */
    const steamTex = makeSteamSpriteTex();
    const steamMat = new THREE.SpriteMaterial({ map: steamTex, transparent: true, opacity: 0.45, depthWrite: false });
    const steamParticles = [];
    const emitPoints = [
      { x: -1.02, y: 1.42, z: -1.55, spread: 0.18, maxH: 1.15 }, // Wok
      { x: -0.14, y: 1.92, z: -1.55, spread: 0.14, maxH: 0.95 }, // Steamer
      { x: 2.58, y: 1.52, z: -0.28, spread: 0.06, maxH: 0.55 },  // Rice cooker vent
    ];
    for (const ep of emitPoints) {
      const count = ep.maxH > 0.8 ? 14 : 6;
      for (let i = 0; i < count; i++) {
        const sp = new THREE.Sprite(steamMat.clone());
        const life = i / count;
        sp.position.set(ep.x, ep.y + life * ep.maxH, ep.z);
        scene.add(sp);
        steamParticles.push({ sp, ep, life, phase: Math.random() * Math.PI * 2 });
      }
    }

    /* ==================== GAME-STYLE ORBIT & FLY-TO CAMERA ==================== */
    const presets = {
      overview:    { yaw: -0.42, pitch: 0.40, dist: 6.45, target: new THREE.Vector3(-0.25, 1.32, -0.55) },
      wok:         { yaw: -0.34, pitch: 0.36, dist: 3.15, target: new THREE.Vector3(-1.02, 1.32, -1.52) },
      steamer:     { yaw: -0.15, pitch: 0.34, dist: 3.15, target: new THREE.Vector3(-0.14, 1.56, -1.52) },
      rice_cooker: { yaw: -1.12, pitch: 0.38, dist: 3.25, target: new THREE.Vector3(2.48, 1.32, -0.25) },
      board:       { yaw: 0.48,  pitch: 0.48, dist: 3.05, target: new THREE.Vector3(-2.22, 1.16, 0.98) },
    };
    const camState = {
      yaw: presets.overview.yaw, pitch: presets.overview.pitch, dist: presets.overview.dist,
      target: presets.overview.target.clone(),
      goalYaw: presets.overview.yaw, goalPitch: presets.overview.pitch, goalDist: presets.overview.dist,
      goalTarget: presets.overview.target.clone(),
    };
    let activeStation = 'wok';
    let dragging = false, moved = false, lastX = 0, lastY = 0;
    const raycaster = new THREE.Raycaster();
    const pointer = new THREE.Vector2();

    const dom = renderer.domElement;
    dom.style.display = 'block'; dom.style.width = '100%'; dom.style.height = '100%';

    dom.addEventListener('pointerdown', (e) => {
      dragging = true; moved = false; lastX = e.clientX; lastY = e.clientY;
      dom.setPointerCapture(e.pointerId);
    });
    dom.addEventListener('pointermove', (e) => {
      if (!dragging) return;
      const dx = e.clientX - lastX, dy = e.clientY - lastY;
      if (Math.abs(dx) + Math.abs(dy) > 3) moved = true;
      lastX = e.clientX; lastY = e.clientY;
      camState.goalYaw -= dx * 0.0075;
      camState.goalPitch = Math.max(0.14, Math.min(1.18, camState.goalPitch + dy * 0.006));
    });
    dom.addEventListener('pointerup', (e) => {
      dragging = false;
      if (!moved) {
        const rect = dom.getBoundingClientRect();
        pointer.x = ((e.clientX - rect.left) / rect.width) * 2 - 1;
        pointer.y = -((e.clientY - rect.top) / rect.height) * 2 + 1;
        raycaster.setFromCamera(pointer, camera);
        const hits = raycaster.intersectObjects(clickTargets, false);
        if (hits.length) {
          const st = hits[0].object.userData.station;
          focusStation(st);
          onSelect?.(st);
        }
      }
    });
    dom.addEventListener('wheel', (e) => {
      e.preventDefault();
      camState.goalDist = Math.max(2.2, Math.min(8.5, camState.goalDist + e.deltaY * 0.003));
    }, { passive: false });

    function focusStation(id) {
      const p = presets[id] || presets.overview;
      camState.goalYaw = p.yaw;
      camState.goalPitch = p.pitch;
      camState.goalDist = p.dist;
      camState.goalTarget.copy(p.target);
      if (id !== 'overview') activeStation = id;
    }

    // Floating 3D-to-2D projected label pins
    const pinAnchors = {
      wok: new THREE.Vector3(-1.02, 1.72, -1.55),
      steamer: new THREE.Vector3(-0.14, 2.02, -1.55),
      rice_cooker: new THREE.Vector3(2.55, 1.66, -0.25),
      board: new THREE.Vector3(-2.25, 1.38, 0.98),
    };
    const pinEls = {};
    container.querySelectorAll('.k3d-pin').forEach((el) => { pinEls[el.dataset.station] = el; });

    let raf = 0, running = false, t = 0;
    const projVec = new THREE.Vector3();

    function animate() {
      if (!running) return;
      raf = requestAnimationFrame(animate);
      t += 0.016;

      // Smooth game-camera damping
      camState.yaw += (camState.goalYaw - camState.yaw) * 0.085;
      camState.pitch += (camState.goalPitch - camState.pitch) * 0.085;
      camState.dist += (camState.goalDist - camState.dist) * 0.085;
      camState.target.lerp(camState.goalTarget, 0.085);

      const cx = camState.target.x + camState.dist * Math.cos(camState.pitch) * Math.sin(camState.yaw);
      const cy = camState.target.y + camState.dist * Math.sin(camState.pitch);
      const cz = camState.target.z + camState.dist * Math.cos(camState.pitch) * Math.cos(camState.yaw);
      camera.position.set(cx, cy, cz);
      camera.lookAt(camState.target);

      // Live animations: flames flicker, food sizzles, curtains sway, sunbeams breathe
      const flicker = 0.88 + Math.sin(t * 14) * 0.14;
      flameWok.scale.set(flicker, flicker, 1);
      flameSteamer.scale.set(1.02 - (flicker - 0.88), 1.02 - (flicker - 0.88), 1);
      foodGroup.position.y = 0.12 + Math.abs(Math.sin(t * 4.5)) * 0.018;
      curtainL.rotation.y = -Math.PI / 2 + 0.14 + Math.sin(t * 1.1) * 0.05;
      curtainR.rotation.y = -Math.PI / 2 - 0.14 - Math.sin(t * 1.1 + 1) * 0.05;
      beamMat.opacity = 0.07 + Math.sin(t * 0.8) * 0.025;
      rcLed.material.color.setHSL(0.09, 1, 0.55 + Math.sin(t * 3) * 0.1);

      // Update selection halo ring under active cookware
      const root = interactiveRoots[activeStation];
      if (root) {
        haloRing.position.set(root.position.x, 1.055, root.position.z);
        const s = 1 + Math.sin(t * 3.5) * 0.08;
        haloRing.scale.set(s, s, 1);
      }

      // 3D volumetric rising steam particles
      for (const p of steamParticles) {
        p.life += 0.008;
        if (p.life >= 1) { p.life = 0; }
        const h = p.life * p.ep.maxH;
        const sway = Math.sin(t * 1.8 + p.phase + p.life * 4) * p.ep.spread;
        p.sp.position.set(p.ep.x + sway - p.life * 0.12, p.ep.y + h, p.ep.z + Math.cos(t + p.phase) * 0.06);
        const scale = 0.22 + p.life * 0.55;
        p.sp.scale.set(scale, scale, 1);
        p.sp.material.opacity = Math.sin(p.life * Math.PI) * 0.42;
      }

      // Project 3D cookware anchors onto 2D screen space for interactive pins
      const cw = container.clientWidth, ch = container.clientHeight;
      for (const [id, vec] of Object.entries(pinAnchors)) {
        const el = pinEls[id];
        if (!el) continue;
        projVec.copy(vec).project(camera);
        const visible = projVec.z < 1;
        el.style.display = visible ? 'inline-flex' : 'none';
        if (visible) {
          const sx = (projVec.x * 0.5 + 0.5) * cw;
          const sy = (-projVec.y * 0.5 + 0.5) * ch;
          el.style.left = sx.toFixed(1) + 'px';
          el.style.top = sy.toFixed(1) + 'px';
        }
      }

      renderer.render(scene, camera);
    }

    function resize() {
      const w = container.clientWidth || 680;
      const h = container.clientHeight || 430;
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      renderer.setSize(w, h);
    }

    return {
      start() { if (!running) { running = true; resize(); animate(); } },
      stop() { running = false; if (raf) cancelAnimationFrame(raf); },
      focus: focusStation,
      resize,
    };
  }

  return { create };
})();
