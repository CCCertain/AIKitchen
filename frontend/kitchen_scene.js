'use strict';

const kitchenScene = (() => {
  const width = 840;
  const height = 510;
  const colors = {
    idle: '#607468', ready: '#356c57', busy: '#26745f',
    paused: '#995a23', due: '#a62f2b', queued: '#98651f', held: '#607468', complete: '#337352',
  };
  const camera = (immersive = false) => immersive
    ? { yaw: -.23, pitch: .39, zoom: .94 } : { yaw: -.31, pitch: .46, zoom: .92 };
  let roomAsset;
  const loadRoom = fetch('/assets/kitchen_room.json')
    .then((response) => response.ok ? response.json() : null)
    .then((data) => {
      if (data?.version === 1 && data.sections) roomAsset = data;
    }).catch(() => {});
  const clamp = (value, min, max) => Math.min(max, Math.max(min, value));
  const shade = (hex, amount) => {
    const value = Number.parseInt(hex.slice(1), 16);
    const channels = [16, 8, 0].map((shift) => Math.round(((value >> shift) & 255) * amount));
    return '#' + channels.map((channel) => channel.toString(16).padStart(2, '0')).join('');
  };

  function model(stations, equipment) {
    const faces = [];
    const markers = new Map();
    const groups = new Map();
    const transforms = new Map();
    for (const { id, kind } of stations) {
      if (!groups.has(kind)) groups.set(kind, []);
      groups.get(kind).push(id);
    }
    function move([x, y, z], station) {
      const transform = transforms.get(station);
      if (!transform) return [x, y, z];
      const { x: baseX, y: baseY, z: baseZ, scale, dx, dz } = transform;
      return [baseX + (x - baseX) * scale + dx, baseY + (y - baseY) * scale,
        baseZ + (z - baseZ) * scale + dz];
    }
    let layer = 0;
    const face = (points, color, station) => faces.push({
      points: station ? points.map((point) => move(point, station)) : points, color, station, layer,
    });
    function box(x, y, z, w, h, d, color, station) {
      const base = [[x, y, z], [x + w, y, z], [x + w, y, z + d], [x, y, z + d]];
      const top = base.map(([px, py, pz]) => [px, py + h, pz]);
      sides(base, top, color, station);
    }
    function round(x, y, z, lower, h, upper, color, station) {
      const ring = Array.from({ length: 16 }, (_, index) => {
        const angle = index * Math.PI / 8;
        return [Math.cos(angle), Math.sin(angle)];
      });
      const base = ring.map(([dx, dz]) => [x + lower * dx, y, z + lower * dz]);
      const top = ring.map(([dx, dz]) => [x + upper * dx, y + h, z + upper * dz]);
      sides(base, top, color, station);
    }
    function sides(base, top, color, station) {
      face(top, color, station);
      base.forEach((point, i) => {
        const next = (i + 1) % base.length;
        const light = .83 + .10 * Math.sin((i + .5) * 2 * Math.PI / base.length);
        face([point, base[next], top[next], top[i]], shade(color, light), station);
      });
    }
    function fixture(name, [x, y, z], station) {
      const mesh = roomAsset?.fixtures?.[name];
      if (!mesh) return false;
      const baseLayer = layer;
      for (const [kind, offset, paint, coordinates] of mesh) {
        layer = baseLayer + offset;
        const color = '#' + paint;
        if (kind === 'box') {
          box(x + coordinates[0], y + coordinates[1], z + coordinates[2], ...coordinates.slice(3), color, station);
        } else {
          const vertices = [];
          for (let i = 0; i < coordinates.length; i += 3) {
            vertices.push([x + coordinates[i], y + coordinates[i + 1], z + coordinates[i + 2]]);
          }
          face(vertices, color, station);
        }
      }
      layer = baseLayer;
      return true;
    }

    const stone = '#e9c594', cream = '#dec199', dark = '#403734', metal = '#716855';
    if (roomAsset) {
      for (const section of Object.values(roomAsset.sections)) {
        for (const [kind, order, paint, coordinates] of section) {
          layer = order;
          const color = '#' + paint;
          if (kind === 'box') box(...coordinates, color);
          else if (kind === 'round') round(...coordinates, color);
          else if (kind === 'face') {
            const vertices = [];
            for (let i = 0; i < coordinates.length; i += 3) vertices.push(coordinates.slice(i, i + 3));
            face(vertices, color);
          }
        }
      }
    } else {
      box(-4.87, -.12, -3.28, 9.74, .10, 6.7, '#aa7448');
      layer = 2;
      box(-4.88, 0, -3.36, 9.76, 4.91, .19, '#d5ab79');
      layer = 20;
      box(-4.39, .06, -2.88, 8.78, 1.25, 1.64, '#9b653d');
      box(-4.44, 1.31, -2.90, 8.88, .16, 1.75, stone);
      layer = 40;
      box(-2.38, .06, .04, 4.93, 1.01, 1.53, '#aa7b59');
      box(-2.48, 1.06, -.09, 5.14, .17, 1.83, '#d8ae82');
    }

    const extras = {
      frying_pan: [-3.82, 1.23, .08], stockpot: [-3.32, 1.23, 1.68],
      air_fryer: [.78, 2.72, -2.66], pressure_cooker: [1.77, 2.72, -2.66],
      blender: [2.81, 2.72, -2.66], kettle: [3.88, 2.72, -2.66],
    };
    const duplicates = {
      wok: [-1.54, 1.23, .65], steamer: [-.14, 1.23, .47],
      rice_cooker: [3.03, 1.47, -2.12], microwave: [1.57, 1.47, -2.17],
      oven: [3.39, .21, -.90], board: [.74, 1.23, .96],
      prep_bowl: [-.82, 1.23, 1.42], sink: [-3.65, 1.23, .83],
      ...extras,
    };
    if (['sink', 'frying_pan', 'stockpot'].some((kind) => groups.has(kind))) {
      layer = 40;
      box(-4.43, .06, -.42, 1.74, 1.05, 2.73, '#a87953');
      box(-4.50, 1.11, -.49, 1.88, .12, 2.87, stone);
      box(-4.37, .20, 2.314, 1.61, .78, .042, '#bd905f');
      box(-3.80, .93, 2.36, .34, .036, .044, '#d5ad72');
    }
    let burner = 0;
    for (const { id, kind } of stations) {
      const peers = groups.get(kind);
      const base = duplicates[kind];
      if (base && peers.length > 1) {
        const index = peers.indexOf(id);
        const [x, y, z] = base;
        const across = peers.length === 2 ? index - .5 : index % 2 - .5;
        const depth = peers.length < 3 ? 0 : Math.floor(index / 2) - .5;
        transforms.set(id, { x, y, z, scale: .52, dx: across * .62, dz: depth * .53 });
      }
      layer = ['wok', 'steamer', 'prep', 'plate', 'board', 'sink', 'prep_bowl', 'frying_pan', 'stockpot'].includes(kind) ? 50 : 30;
      switch (kind) {
        case 'prep':
          markers.set(id, [-.13, 1.02, 1.77]);
          break;
        case 'board':
          box(.19, 1.23, .90, 1.06, .065, .55, '#efce9d', id);
          box(.35, 1.295, 1.02, .20, .11, .13, '#678f56', id);
          box(.59, 1.295, 1.11, .13, .08, .14, '#cb7753', id);
          box(.76, 1.295, 1.02, .37, .024, .085, metal, id);
          markers.set(id, [.65, 1.66, 1.15]);
          break;
        case 'plate': {
          const color = { porcelain: '#fff0d3', celadon: '#82a18a', wood: '#bb8259' }[equipment.tableware] ?? '#fff0d3';
          round(1.59, 1.23, .50, .43, .065, .53, color, id);
          round(1.59, 1.296, .50, .35, .018, .35, shade(color, .89), id);
          round(2.02, 1.23, 1.18, .24, .14, .31, color, id);
          box(1.80, 1.23, .89, .033, .042, .52, dark, id);
          markers.set(id, [1.61, 1.68, .50]);
          break;
        }
        case 'burner': {
          const x = -3.38 + burner++ * 1.05;
          const gas = equipment.stove !== 'induction';
          markers.set(id, [x, 2.05, -1.98]);
          if (fixture(gas ? 'gas' : 'induction', [x, 1.47, -1.98], id)) break;
          box(x - .46, 1.47, -2.43, .92, .09, .93, dark, id);
          round(x, 1.56, -1.98, .35, gas ? .10 : .02, .35, gas ? metal : '#485d5c', id);
          round(x, gas ? 1.66 : 1.58, -1.98, .22, .018, .22, dark, id);
          round(x, 1.56, -1.56, .05, .045, .05, cream, id);
          if (gas) {
            box(x - .38, 1.66, -2.01, .15, .04, .065, dark, id);
            box(x + .23, 1.66, -2.01, .15, .04, .065, dark, id);
          }
          break;
        }
        case 'wok':
          markers.set(id, [-1.53, 1.99, .65]);
          if (fixture(kind, base, id)) break;
          round(-1.54, 1.23, .65, .29, .32, .55, dark, id);
          round(-1.54, 1.551, .65, .51, .018, .51, metal, id);
          box(-2.29, 1.43, .59, .46, .08, .115, dark, id);
          break;
        case 'steamer':
          markers.set(id, [-.14, 2.27, .47]);
          if (fixture(kind, base, id)) break;
          round(-.14, 1.24, .47, .36, .47, .37, metal, id);
          round(-.14, 1.70, .47, .39, .10, .31, cream, id);
          round(-.14, 1.80, .47, .075, .085, .075, dark, id);
          break;
        case 'rice_cooker':
          markers.set(id, [3.03, 2.58, -2.12]);
          if (fixture(kind, base, id)) break;
          round(3.03, 1.48, -2.12, .44, .58, .44, '#a6a17c', id);
          round(3.03, 1.55, -2.12, .447, .028, .447, '#c5af7c', id);
          round(3.03, 2.06, -2.12, .45, .11, .42, cream, id);
          box(2.90, 1.73, -1.70, .27, .12, .05, dark, id);
          break;
        case 'microwave':
          markers.set(id, [1.57, 2.45, -2.17]);
          if (fixture(kind, [1.57, 1.47, -2.27], id)) break;
          box(.90, 1.47, -2.69, 1.35, .62, .83, cream, id);
          box(1.02, 1.57, -1.855, .88, .42, .035, dark, id);
          box(1.98, 1.61, -1.854, .12, .32, .045, metal, id);
          break;
        case 'sink':
          markers.set(id, [-3.63, 1.84, .85]);
          if (fixture(kind, base, id)) break;
          box(-4.13, 1.23, .45, .92, .06, .74, metal, id);
          box(-3.99, 1.29, .57, .65, .014, .51, dark, id);
          box(-3.91, 1.29, .52, .08, .30, .075, cream, id);
          box(-3.91, 1.55, .52, .30, .06, .075, cream, id);
          break;
        case 'prep_bowl':
          markers.set(id, [-.82, 1.73, 1.42]);
          if (fixture(kind, base, id)) break;
          round(-.82, 1.23, 1.42, .13, .17, .28, '#bc784f', id);
          round(-.82, 1.40, 1.42, .23, .018, .23, '#e7af77', id);
          break;
        case 'frying_pan':
        case 'stockpot':
        case 'air_fryer':
        case 'pressure_cooker':
        case 'blender':
        case 'kettle': {
          const [x, y, z] = extras[kind];
          markers.set(id, [x, y + (kind === 'frying_pan' ? .30 : .80), z]);
          if (fixture(kind, base, id)) break;
          if (kind === 'frying_pan') {
            round(x, y, z, .29, .09, .35, dark, id);
            box(x + .28, y + .05, z - .05, .38, .047, .10, metal, id);
          } else if (kind === 'air_fryer') {
            box(x - .31, y, z - .26, .62, .56, .52, dark, id);
            box(x - .22, y + .13, z + .26, .44, .06, .035, metal, id);
          } else if (kind === 'blender') {
            round(x, y, z, .27, .16, .25, dark, id);
            round(x, y + .16, z, .15, .45, .23, '#9cb9b6', id);
            round(x, y + .61, z, .23, .04, .23, metal, id);
          } else {
            const body = kind === 'pressure_cooker' ? '#799889' : metal;
            round(x, y, z, .27, .39, .30, body, id);
            round(x, y + .39, z, .30, .067, .24, cream, id);
            box(x - .035, y + .45, z - .04, .07, .065, .08, dark, id);
            if (kind === 'kettle') box(x - .25, y + .29, z - .07, .40, .105, .12, cream, id);
          }
          break;
        }
        case 'oven':
          markers.set(id, [3.39, .94, -.72]);
          if (fixture(kind, [3.39, .21, -1.03], id)) break;
          box(2.82, .21, -1.161, 1.14, .99, .14, dark, id);
          box(2.93, .36, -1.018, .90, .54, .045, metal, id);
          box(2.92, .94, -1.012, .91, .045, .09, cream, id);
          break;
      }
    }
    for (const [id, point] of markers) markers.set(id, move(point, id));
    return { faces, markers };
  }

  function create(canvas, view, onSelect, immersive = false) {
    const context = canvas.getContext('2d');
    const scenery = document.createElement('canvas');
    const landscape = scenery.getContext('2d');
    let room, equipment, stations = [], markerPoints = [], surfaces = [], selected = '';
    let hovered = '';
    let viewKey;
    let statuses = new Map();
    const points = new Map();
    let moved = false;

    function paintRoom() {
      const width = canvas.width, height = canvas.height;
      scenery.width = width;
      scenery.height = height;
      const portrait = immersive && width < height * .8;
      const resolution = Math.min(width / (portrait ? 7.6 : 10.5), height / (immersive ? 5.55 : 8.4));
      const a = Math.cos(view.yaw), b = Math.sin(view.yaw);
      const c = Math.cos(view.pitch), d = Math.sin(view.pitch);
      function project([x, y, z]) {
        const across = x * a - z * b;
        const toward = x * b + z * a;
        const depth = toward * c + y * d;
        const scale = resolution * view.zoom * 17 / (17 - depth);
        const horizon = portrait ? .52 : immersive ? .64 : .62;
        return { x: width / 2 + across * scale, y: height * horizon + (toward * d - y * c) * scale, depth };
      }
      const background = landscape.createLinearGradient(0, 0, width * .72, height);
      const [cream, honey, walnut] = roomAsset?.background ?? ['efd5ac', 'a16b47', '4d3128'];
      background.addColorStop(0, '#' + cream);
      background.addColorStop(.6, '#' + honey);
      background.addColorStop(1, '#' + walnut);
      landscape.fillStyle = background;
      landscape.fillRect(0, 0, width, height);
      surfaces = room.faces.map((face) => {
        const points = face.points.map(project);
        const path = new Path2D();
        points.forEach(({ x, y }, index) => {
          if (index === 0) path.moveTo(x, y);
          else path.lineTo(x, y);
        });
        path.closePath();
        const depth = points.reduce((sum, point) => sum + point.depth, 0) / points.length;
        return { ...face, path, depth };
      }).sort((left, right) => left.layer - right.layer || left.depth - right.depth);
      for (const { path, color } of surfaces) {
        landscape.fillStyle = color;
        landscape.fill(path);
        if (color.length === 7) {
          landscape.strokeStyle = color;
          landscape.lineWidth = .58;
          landscape.stroke(path);
        }
      }
      if (roomAsset?.windowLight) {
        const light = project(roomAsset.windowLight);
        const halo = landscape.createRadialGradient(light.x, light.y, 0, light.x, light.y, resolution * 3.9);
        halo.addColorStop(0, '#fff2bf76');
        halo.addColorStop(.31, '#ffdd924b');
        halo.addColorStop(1, '#ffce7900');
        landscape.fillStyle = halo;
        landscape.fillRect(0, 0, width, height);
      }
      markerPoints = stations.filter(({ id }) => room.markers.has(id))
        .map(({ id, kind }) => ({ id, kind, ...project(room.markers.get(id)) }));
    }

    function draw() {
      if (!context || !landscape || !room) return;
      const width = canvas.width, height = canvas.height;
      const key = [width, height, view.yaw, view.pitch, view.zoom].join('/');
      if (viewKey !== key) {
        paintRoom();
        viewKey = key;
      }
      context.drawImage(scenery, 0, 0);
      const appearance = { idle: 5, ready: 7, busy: 9, paused: 9, due: 11, queued: 7, held: 5, complete: 8 };
      for (const { id, kind, x, y } of markerPoints) {
        const status = statuses.get(id) ?? 'idle';
        const radius = appearance[status] * (immersive ? clamp(width / 840, 1, 1.45) : 1);
        if (status === 'busy' && ['wok', 'steamer', 'rice_cooker', 'stockpot'].includes(kind)) {
          const vapor = context.createLinearGradient(0, y + 18, 0, y - 35);
          vapor.addColorStop(0, '#fff5dfa5');
          vapor.addColorStop(1, '#fff5df00');
          context.strokeStyle = vapor;
          context.lineWidth = 3;
          context.lineCap = 'round';
          for (const offset of [-10, 10]) {
            context.beginPath();
            context.moveTo(x + offset, y + 16);
            context.bezierCurveTo(x + offset + 12, y + 2, x + offset - 8, y - 11, x + offset + 4, y - 31);
            context.stroke();
          }
        }
        context.beginPath();
        context.arc(x, y, radius + 3, 0, 2 * Math.PI);
        context.fillStyle = id === selected ? '#3c593e' : '#fff2d7';
        context.shadowColor = '#422b1db0';
        context.shadowBlur = 6;
        context.fill();
        context.shadowBlur = 0;
        context.beginPath();
        context.arc(x, y, radius, 0, 2 * Math.PI);
        context.fillStyle = colors[status];
        context.fill();
        if (['due', 'complete'].includes(status)) {
          context.font = 'bold 15px sans-serif';
          context.textAlign = 'center';
          context.textBaseline = 'middle';
          context.fillStyle = 'white';
          context.fillText(status === 'due' ? '!' : '✓', x, y + 1);
        }
      }
      const label = markerPoints.find(({ id }) => id === (hovered || selected));
      if (label) {
        const status = { ready: '可开始', busy: '使用中', paused: '暂停', due: '现在检查', queued: '待检查',
          held: '同一步骤占用', complete: '刚完成' }[statuses.get(label.id)];
        const text = label.id + (status ? ' · ' + status : '');
        context.font = '600 14px sans-serif';
        const wide = context.measureText(text).width + 24;
        const left = clamp(label.x - wide / 2, 4, width - wide - 4);
        const top = Math.max(4, label.y - 48);
        context.beginPath();
        context.roundRect(left, top, wide, 28, 6);
        context.fillStyle = '#412d21eb';
        context.fill();
        context.textAlign = 'center';
        context.textBaseline = 'middle';
        context.fillStyle = '#fff4df';
        context.fillText(text, left + wide / 2, top + 14);
      }
    }

    function position(event) {
      const rect = canvas.getBoundingClientRect();
      return { x: canvas.width * (event.clientX - rect.left) / rect.width,
        y: canvas.height * (event.clientY - rect.top) / rect.height };
    }
    function changeView(yaw, pitch, zoom = 1) {
      view.yaw = clamp(view.yaw + yaw, -.76, .76);
      view.pitch = clamp(view.pitch + pitch, .28, .94);
      view.zoom = clamp(view.zoom * zoom, .7, 1.55);
      draw();
    }
    canvas.addEventListener('pointerdown', (event) => {
      if (event.button !== 0) return;
      moved = points.size !== 0;
      const point = position(event);
      points.set(event.pointerId, { start: point, previous: point });
      canvas.setPointerCapture(event.pointerId);
    });
    function stationNear(x, y) {
      const nearest = markerPoints.map((mark) => ({ ...mark, distance: Math.hypot(x - mark.x, y - mark.y) }))
        .filter((mark) => mark.distance < 22).sort((a, b) => a.distance - b.distance)[0];
      return nearest?.id ?? surfaces.findLast(({ path }) => context.isPointInPath(path, x, y))?.station;
    }
    canvas.addEventListener('pointermove', (event) => {
      const point = points.get(event.pointerId);
      if (!point) {
        if (event.pointerType !== 'mouse') return;
        const { x, y } = position(event);
        const candidate = stationNear(x, y) ?? '';
        if (candidate !== hovered) {
          hovered = candidate;
          canvas.classList.toggle('kitchen-at-station', Boolean(hovered));
          draw();
        }
        return;
      }
      const next = position(event), old = point.previous;
      const distance = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
      const other = [...points].find(([id]) => id !== event.pointerId)?.[1].previous;
      if (other) {
        changeView(0, 0, distance(next, other) / Math.max(1, distance(old, other)));
      } else if (moved || distance(next, point.start) > 6) {
        moved = true;
        changeView((next.x - old.x) * .003, (next.y - old.y) * .0025);
      }
      point.previous = next;
    });
    canvas.addEventListener('pointerup', (event) => {
      if (!points.delete(event.pointerId) || moved) return;
      const { x, y } = position(event);
      const id = stationNear(x, y);
      if (id) onSelect?.(id);
    });
    canvas.addEventListener('pointerleave', () => {
      if (!hovered) return;
      hovered = '';
      canvas.classList.remove('kitchen-at-station');
      draw();
    });
    for (const name of ['pointercancel', 'lostpointercapture']) {
      canvas.addEventListener(name, (event) => points.delete(event.pointerId));
    }
    const viewController = {
      setModel(items, configuration) {
        stations = items;
        equipment = configuration;
        room = model(stations, equipment);
        viewKey = null;
        draw();
      },
      setState(next, active) { statuses = next; selected = active; draw(); },
      changeView,
      resize() {
        if (!immersive) return;
        const bounds = canvas.getBoundingClientRect();
        if (bounds.width === 0 || bounds.height === 0) return;
        const width = Math.round(bounds.width), height = Math.round(bounds.height);
        if (canvas.width !== width || canvas.height !== height) {
          canvas.width = width;
          canvas.height = height;
        }
        draw();
      },
      reset() { Object.assign(view, camera(immersive)); draw(); },
    };
    if (!roomAsset) {
      loadRoom.then(() => {
        if (roomAsset && equipment && canvas.isConnected) viewController.setModel(stations, equipment);
      });
    }
    return viewController;
  }

  return { create, camera, width, height };
})();
