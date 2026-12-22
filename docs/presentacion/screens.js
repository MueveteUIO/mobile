/* MuéveteUIO · mockups de pantallas (rediseño Quito 2026).
   Uso: <div class="phone" data-screen="home"></div> y luego UIO.renderAll().
   Los mapas se dibujan con geo.js, generado desde el dataset real de la app. */
(function () {
  'use strict';

  const MODE = {
    metro: { v: 'metro', icon: 'subway' },
    trolebus: { v: 'trole', icon: 'directions_railway' },
    ecovia: { v: 'eco', icon: 'eco' },
    corredor: { v: 'corr', icon: 'directions_bus' },
    alimentador: { v: 'ali', icon: 'airport_shuttle' },
    bus_urbano: { v: 'bus', icon: 'directions_bus' },
    interparroquial: { v: 'inter', icon: 'landscape' },
  };

  const ms = (name, fill) => `<span class="ms${fill ? ' f' : ''}" aria-hidden="true">${name}</span>`;
  const chip = (mode, label) =>
    `<span class="chip-line m-${MODE[mode].v}">${ms(MODE[mode].icon, true)}<b>${label}</b></span>`;
  const walk = (min) => `<span class="chip-line walk">${ms('directions_walk')}<b>${min}′</b></span>`;
  const sep = `<span class="sep">${ms('chevron_right')}</span>`;

  const statusBar = (over) =>
    `<div class="sb${over ? ' over' : ''}"><span class="num" style="font-size:15px">07:02</span>` +
    `<span>${ms('signal_cellular_alt', true)}${ms('wifi', true)}${ms('battery_5_bar', true)}</span></div>`;

  const nav = (on) => {
    const items = [
      ['map', 'Mapa'], ['route', 'Líneas'], ['calendar_month', 'Planificar'], ['person', 'Perfil'],
    ];
    return `<div class="nav">${items
      .map(([i, l]) => `<div class="${l === on ? 'on' : ''}"><span class="ind">${ms(i, l === on)}</span>${l}</div>`)
      .join('')}</div>`;
  };

  /* ---------- Map ---------- */
  function mapView(region, w, h, opts) {
    const geo = window.UIO_GEO && window.UIO_GEO.regions[region];
    if (!geo) return { svg: '', at: () => ({ left: 0, top: 0 }) };
    const o = Object.assign({ zoom: 1, hi: [], center: null, labels: [] }, opts || {});
    if (o.fit) {
      // Frame the highlighted line's stops with some padding.
      const pts = geo.lines.filter((l) => o.hi.includes(l.id)).flatMap((l) => l.stops);
      const xs = pts.map((p) => p[0]), ys = pts.map((p) => p[1]);
      const bw = (Math.max(...xs) - Math.min(...xs)) * 1.3, bh = (Math.max(...ys) - Math.min(...ys)) * 1.3;
      const base = Math.min(geo.w, (geo.h * w) / h);
      const need = Math.max(bw, (bh * w) / h);
      o.zoom = base / need;
      o.center = [(Math.max(...xs) + Math.min(...xs)) / 2, (Math.max(...ys) + Math.min(...ys)) / 2];
    }
    const vw = Math.min(geo.w, (geo.h * w) / h) / o.zoom;
    const vh = (vw * h) / w;
    const c = o.center || [geo.w / 2, geo.h / 2];
    const clamp = (v, max) => (o.fit ? v : Math.max(0, Math.min(max, v)));
    const vx = clamp(c[0] - vw / 2, geo.w - vw);
    const vy = clamp(c[1] - vh / 2, geo.h - vh);
    const k = w / vw; // px per unit, used to keep strokes constant on screen
    const hi = new Set(o.hi);
    const lines = geo.lines.slice().sort((a, b) => (hi.has(a.id) ? 1 : 0) - (hi.has(b.id) ? 1 : 0));
    const col = (l) => `var(--m-${MODE[l.mode].v})`;
    let paths = '';
    for (const l of lines) {
      const isHi = hi.has(l.id);
      const dim = hi.size && !isHi;
      const sw = (isHi ? 6.5 : dim ? 2.2 : 3.4) / k;
      paths += `<path d="${l.d}" style="fill:none;stroke:var(--casing);stroke-width:${sw + 3 / k};stroke-linecap:round;stroke-linejoin:round"/>`;
      paths += `<path d="${l.d}" style="fill:none;stroke:${dim ? 'var(--line)' : col(l)};stroke-width:${sw};stroke-linecap:round;stroke-linejoin:round"/>`;
      if (isHi || (!hi.size && o.stops)) {
        for (const [x, y] of l.stops) {
          paths += `<circle cx="${x}" cy="${y}" r="${(isHi ? 3.6 : 2.4) / k}" style="fill:var(--casing);stroke:${col(l)};stroke-width:${1.8 / k}"/>`;
        }
      }
    }
    const blocks = 22 / k;
    const labels = o.labels
      .map(([t, x, y]) => `<text class="lbl" x="${x}" y="${y}" style="font-size:${10.5 / k}px;stroke:var(--map);stroke-width:${3 / k}px;paint-order:stroke">${t}</text>`)
      .join('');
    const svg =
      `<svg viewBox="${vx} ${vy} ${vw} ${vh}" preserveAspectRatio="xMidYMid slice" aria-hidden="true">` +
      `<defs><pattern id="blk-${region}" width="${blocks}" height="${blocks}" patternUnits="userSpaceOnUse" patternTransform="rotate(14)">` +
      `<rect x="${blocks * 0.08}" y="${blocks * 0.08}" width="${blocks * 0.84}" height="${blocks * 0.84}" rx="${blocks * 0.06}" style="fill:var(--map-block)"/></pattern></defs>` +
      `<rect x="${vx}" y="${vy}" width="${vw}" height="${vh}" fill="url(#blk-${region})"/>` +
      (o.parks || [])
        .map(([x, y, r]) => `<ellipse cx="${x}" cy="${y}" rx="${r}" ry="${r * 0.7}" style="fill:var(--map-park)"/>`)
        .join('') +
      paths + labels + `</svg>`;
    const at = (p) => ({ left: ((p[0] - vx) / vw) * w, top: ((p[1] - vy) / vh) * h });
    return { svg, at, geo };
  }
  const place = (region, name) => window.UIO_GEO.regions[region].places[name];
  const stopOf = (region, id, i) => {
    const l = window.UIO_GEO.regions[region].lines.find((x) => x.id === id);
    return l.stops[Math.min(i, l.stops.length - 1)];
  };
  const nearStop = (region, id, ref, k) => {
    const l = window.UIO_GEO.regions[region].lines.find((x) => x.id === id);
    const d = (p) => (p[0] - ref[0]) ** 2 + (p[1] - ref[1]) ** 2;
    return l.stops.slice().sort((a, b) => d(a) - d(b))[k];
  };
  const pinAt = (pos, icon, cls) =>
    `<div class="pin ${cls || ''}" style="left:${pos.left}px;top:${pos.top}px">${ms(icon, true)}</div>`;

  /* ---------- Screens ---------- */
  const S = {};

  S.home = () => {
    const W = 340, H = 740;
    const recreo = place('sur', 'recreo');
    const m = mapView('sur', W, H, {
      zoom: 1.4, center: [recreo[0] + 20, recreo[1] + 21], stops: true,
      parks: [[recreo[0] + 85, recreo[1] - 95, 22]],
      labels: [['El Recreo', recreo[0] - 52, recreo[1] + 20], ['Chimbacalle', recreo[0] + 62, recreo[1] - 60], ['La Magdalena', recreo[0] - 70, recreo[1] - 95]],
    });
    const me = m.at(recreo);
    const p1 = m.at(nearStop('sur', 'eco_e1', recreo, 2));
    const p2 = m.at(nearStop('sur', 'trole_c1', recreo, 4));
    const p3 = m.at(nearStop('sur', 'metro_l1', recreo, 1));
    return `<div class="scr">
      <div class="map" style="position:absolute;inset:0">${m.svg}</div>
      ${statusBar(true)}
      <div style="position:absolute;left:12px;right:12px;top:36px;height:52px;border-radius:26px;background:var(--c-low);box-shadow:0 3px 12px rgba(10,20,40,.18);display:flex;align-items:center;gap:12px;padding:0 8px 0 16px;z-index:2">
        ${ms('search')}<span style="flex:1;font-size:16px;color:var(--fg-2)">¿A dónde vas?</span>
        <span style="width:36px;height:36px;border-radius:18px;background:var(--pc);color:var(--on-pc);display:grid;place-items:center;font-weight:700">D</span>
      </div>
      <div style="position:absolute;left:12px;top:98px;z-index:2"><span class="tag alert" style="box-shadow:0 2px 8px rgba(0,0,0,.15)">${ms('campaign', true)}9 avisos en vivo cerca de ti</span></div>
      ${pinAt(p1, 'schedule')}${pinAt(p2, 'groups')}${pinAt(p3, 'check_circle', 'ok')}
      <div class="me" style="left:${me.left}px;top:${me.top}px"></div>
      <div class="fab-sq" style="right:14px;bottom:368px">${ms('my_location')}</div>
      <div style="position:absolute;right:14px;bottom:300px;height:56px;border-radius:18px;background:var(--s);color:var(--on-s);display:flex;align-items:center;gap:8px;padding:0 20px 0 16px;font-weight:700;font-size:15px;box-shadow:0 6px 16px rgba(120,10,15,.35);z-index:2">${ms('campaign', true)}Reportar</div>
      <div class="sheet" style="position:absolute;left:0;right:0;bottom:76px;height:212px;padding:0 16px">
        <div class="grab"></div>
        <div class="sec" style="margin-top:8px">Cerca de ti</div>
        <div class="row">${chip('metro', 'L1')}<div class="grow"><div class="t">El Recreo</div><div class="st">4 min a pie · pasa cada 4 min</div></div>${ms('chevron_right')}</div>
        <div class="row">${chip('ecovia', 'E1')}<div class="grow"><div class="t">Ecovía El Recreo</div><div class="st">2 min a pie · <span style="color:var(--s);font-weight:700">demora reportada</span></div></div>${ms('chevron_right')}</div>
      </div>
      <div style="position:absolute;left:0;right:0;bottom:0">${nav('Mapa')}</div>
    </div>`;
  };

  S.search = () => `<div class="scr">
    ${statusBar()}
    <div class="ab"><span class="ib">${ms('arrow_back')}</span><h1>Planear viaje</h1></div>
    <div class="body">
      <div style="display:flex;gap:8px;align-items:center">
        <div style="flex:1;display:grid;gap:8px">
          <div class="field">${ms('trip_origin')}<div><small>Desde</small><b>CC El Recreo</b></div></div>
          <div class="field on">${ms('location_on', true)}<div style="flex:1"><small style="color:var(--p)">Hasta</small><b>Escuela Politécnica Nacional</b></div>${ms('close')}</div>
        </div>
        <span class="ib" style="width:40px;height:40px;display:grid;place-items:center">${ms('swap_vert')}</span>
      </div>
      <div style="display:flex;gap:8px;margin-top:12px"><span class="pill">${ms('my_location')}Mi ubicación</span><span class="pill">${ms('map')}Elegir en el mapa</span></div>
      <div class="row" style="margin-top:8px">${ms('schedule')}<div class="grow"><div class="t">Salir ahora</div><div class="st">Cambiar a «Llegar a las…»</div></div>${ms('expand_more')}</div>
      <div class="row">${ms('school')}<div class="grow"><div class="t">Tarifa reducida</div><div class="st">Estudiantes, tercera edad y personas con discapacidad</div></div><span class="switch"></span></div>
      <div class="sec">Tus lugares</div>
      <div class="row"><span class="ico-c">${ms('home', true)}</span><div class="grow"><div class="t">Casa</div><div class="st">CC El Recreo · Sur</div></div></div>
      <div class="row"><span class="ico-c">${ms('school', true)}</span><div class="grow"><div class="t">U</div><div class="st">EPN · Ladrón de Guevara E11-253</div></div></div>
      <div class="sec">Lugares conocidos</div>
      <div class="row"><span class="ico-c">${ms('location_on')}</span><div class="grow"><div class="t">Universidad Central</div><div class="st">Ciudadela Universitaria</div></div></div>
    </div>
    <div style="padding:12px 16px 22px"><div class="btn fill">${ms('directions')}Ver rutas</div></div>
  </div>`;

  S.results = () => `<div class="scr">
    ${statusBar()}
    <div class="ab"><span class="ib">${ms('arrow_back')}</span><h1>CC El Recreo → EPN<small>Hoy, salir ahora · tarifa normal</small></h1><span class="ib">${ms('tune')}</span></div>
    <div class="body">
      <div class="seg"><div class="on">${ms('check')}Más rápida</div><div>Menos buses</div><div>Más barata</div></div>
      <div style="height:12px"></div>
      <div class="card best">
        <div class="top"><span class="dur">30 min</span><span class="hrs">06:19 – 06:49</span><span class="cost">$0,80</span></div>
        <div class="legs">${walk(3)}${sep}${chip('metro', 'L1')}${sep}${walk(2)}${sep}${chip('ecovia', 'E1')}</div>
        <div class="meta">1 transbordo · 766 m a pie · Metro se paga aparte</div>
        <div class="go">Toma el Metro L1 en El Recreo a las 06:24</div>
        <div style="margin-top:8px;display:flex;gap:6px"><span class="tag sun">${ms('bolt', true)}Más rápida</span><span class="tag alert">${ms('schedule', true)}E1: demora hace 6 min</span></div>
      </div>
      <div class="card">
        <div class="top"><span class="dur">31 min</span><span class="hrs">06:19 – 06:50</span><span class="cost">$0,45</span></div>
        <div class="legs">${walk(3)}${sep}${chip('metro', 'L1')}${sep}${walk(14)}</div>
        <div class="meta">Sin transbordos · 1,4 km a pie</div>
        <div style="margin-top:8px"><span class="tag warn">${ms('directions_bus', true)}Menos buses</span></div>
      </div>
      <div class="card">
        <div class="top"><span class="dur">34 min</span><span class="hrs">06:19 – 06:53</span><span class="cost">$0,35</span></div>
        <div class="legs">${walk(1)}${sep}${chip('ecovia', 'E1')}${sep}${walk(4)}</div>
        <div class="meta">Sin transbordos · 541 m a pie</div>
        <div style="margin-top:8px"><span class="tag warn">${ms('payments', true)}Más barata</span></div>
      </div>
    </div>
  </div>`;

  S.itinerary = () => {
    const W = 340, H = 330;
    const r = place('trip', 'recreo'), e = place('trip', 'epn');
    const m = mapView('trip', W, H, { zoom: 1.0, hi: ['metro_l1', 'eco_e1'], center: [(r[0] + e[0]) / 2, (r[1] + e[1]) / 2] });
    const a = m.at(r), b = m.at(e);
    const step = (time, rail, dot, html) =>
      `<div class="st-row"><div class="time">${time}</div><div class="rail">${rail}${dot}</div><div class="txt">${html}</div></div>`;
    return `<div class="scr">
      <div class="map" style="height:${H}px;flex:none">${m.svg}
        <div class="me" style="left:${a.left}px;top:${a.top}px"></div>
        <div style="position:absolute;left:${b.left}px;top:${b.top}px;transform:translate(-50%,-100%);color:var(--s)">${ms('location_on', true).replace('class="ms f"', 'class="ms f" style="font-size:38px"')}</div>
        <div class="fab-sq" style="left:12px;top:38px;border-radius:22px">${ms('arrow_back')}</div>
      </div>
      ${statusBar(true)}
      <div class="sheet" style="flex:1;margin-top:-22px;padding:0 16px">
        <div class="grab"></div>
        <div style="display:flex;align-items:baseline;gap:10px;margin-top:6px"><span class="num" style="font-size:36px;font-weight:700">30 min</span><span style="font-weight:700">Llegas a las 06:49</span></div>
        <div class="st" style="color:var(--fg-2);font-size:13px">$0,80 en total · 1 transbordo · 766 m a pie</div>
        <div class="tl" style="margin-top:14px">
          ${step('06:19', '<i class="dots"></i>', `<span class="dot ring"></span>`, '<b>Sal</b> de CC El Recreo<div class="st">Camina 264 m hasta la estación El Recreo</div>')}
          ${step('06:24', '<i style="background:var(--m-metro)"></i>', `<span class="dot m-metro">${ms('subway', true)}</span>`, `<b>Toma</b> ${chip('metro', 'L1')} hacia El Labrador<div class="st">3 paradas · 10 min · cada 4 min</div>`)}
          ${step('06:34', '<i class="dots"></i>', `<span class="dot" style="background:var(--m-walk)">${ms('directions_walk', true)}</span>`, '<b>Bájate</b> en La Alameda<div class="st">Camina 125 m a la Ecovía Simón Bolívar</div>')}
          ${step('06:37', '<i style="background:var(--m-eco)"></i>', `<span class="dot m-eco">${ms('eco', true)}</span>`, `<b>Toma</b> ${chip('ecovia', 'E1')} hacia Las Universidades<div class="st"><span style="color:var(--s);font-weight:700">Demora reportada hace 6 min</span> · 2 paradas</div>`)}
        </div>
      </div>
      <div style="padding:10px 16px 20px;background:var(--c-low)"><div class="btn fill">${ms('navigation', true)}Iniciar viaje</div></div>
    </div>`;
  };

  S.trip = () => {
    const W = 340, H = 250;
    const m = mapView('trip', W, H, { zoom: 1.7, hi: ['metro_l1', 'eco_e1'], center: stopOf('trip', 'metro_l1', 3) });
    const me = m.at(stopOf('trip', 'metro_l1', 3));
    return `<div class="scr">
      <div class="next">
        ${statusBar().replace('class="sb"', 'class="sb" style="color:inherit;padding:0 2px"')}
        <div style="display:flex;align-items:center;gap:8px;margin-top:6px">${chip('metro', 'L1')}<span style="font-weight:700">Metro hacia El Labrador</span></div>
        <div class="big">Bájate en La Alameda</div>
        <div class="st">En 2 paradas, a las 06:34. Luego camina 2 min a la Ecovía.</div>
        <div class="prog"><i></i></div>
      </div>
      <div class="map" style="height:${H}px;flex:none;margin-top:-28px;z-index:0">${m.svg}<div class="me" style="left:${me.left}px;top:${me.top}px"></div></div>
      <div class="body" style="padding-top:14px">
        <div class="row">${ms('notifications_active', true)}<div class="grow"><div class="t">Te avisamos una parada antes</div><div class="st">Vibración y notificación</div></div><span class="switch on"></span></div>
        <div class="row"><span class="ico-c" style="background:var(--sc);color:var(--on-sc)">${ms('schedule', true)}</span><div class="grow"><div class="t">Ecovía E1 con demora</div><div class="st">Reportado hace 6 min · 4 lo confirman</div></div></div>
      </div>
      <div style="padding:10px 16px 20px;display:flex;gap:10px"><div class="btn red" style="flex:1">${ms('campaign', true)}Reportar</div><div class="btn out" style="flex:1">Terminar viaje</div></div>
    </div>`;
  };

  S.lines = () => {
    const row = (mode, badge, title, ends, svc, approx) =>
      `<div class="row" style="align-items:flex-start;padding:10px 0">${chip(mode, badge)}<div class="grow"><div class="t">${title}</div><div class="st">${ends}</div><div class="st">${svc}</div>${approx ? '<span class="tag warn" style="margin-top:5px">' + ms('help', true) + 'Dato por verificar</span>' : ''}</div></div>`;
    return `<div class="scr">
      ${statusBar()}
      <div class="ab" style="padding-left:16px"><h1>Líneas</h1><span class="ib">${ms('star')}</span></div>
      <div class="body">
        <div class="field" style="border-radius:26px;background:var(--c)">${ms('search')}<span style="color:var(--fg-2)">Cooperativa, línea o parada</span></div>
        <div style="display:flex;gap:6px;margin:12px 0 4px;overflow:hidden"><span class="pill sel">${ms('check')}Todas</span><span class="pill">Metro</span><span class="pill">Trole</span><span class="pill">Ecovía</span><span class="pill">Buses</span></div>
        ${row('bus_urbano', 'Guadalajara', 'Guadalajara', 'Pueblo Blanco ↔ Asamblea Nacional', '05:30–21:30 · cada 6–10 min', true)}
        ${row('bus_urbano', 'CATAR Marín', 'CATAR · Carcelén – La Marín', 'Carcelén Bajo ↔ La Marín', '05:30–21:30 · cada 8–15 min', true)}
        ${row('bus_urbano', 'CATAR Ejido', 'CATAR · El Ejido – Carcelén', 'El Ejido ↔ Carcelén Bajo, por la Brasilia', '05:30–21:30 · cada 8–15 min', true)}
        ${row('metro', 'L1', 'Metro de Quito L1', 'Quitumbe ↔ El Labrador', '05:30–23:00 · cada 4–8 min')}
        ${row('trolebus', 'C4', 'Trole C4', 'Quitumbe ↔ La Colón', '05:00–23:00 · cada 5–10 min')}
      </div>
      ${nav('Líneas')}
    </div>`;
  };

  S.line = () => {
    const W = 308, H = 200;
    const m = mapView('norte', W, H, { hi: ['bus_guadalajara_pueblo_blanco'], fit: true });
    const stop = (name, sub, extra, first, last) =>
      `<div class="st-row" style="display:grid;grid-template-columns:28px 1fr;gap:0 10px;min-height:44px">
        <div class="rail" style="position:relative;display:flex;justify-content:center">${last ? '' : '<i style="position:absolute;top:14px;bottom:-4px;width:5px;background:var(--m-bus);border-radius:3px"></i>'}
        <span style="width:14px;height:14px;border-radius:50%;box-sizing:border-box;background:var(--bg);border:3px solid var(--m-bus);margin-top:2px;position:relative;z-index:1${first || last ? ';width:18px;height:18px;border-width:5px;margin-left:0' : ''}"></span></div>
        <div style="padding-bottom:8px"><b>${name}</b><div class="st" style="color:var(--fg-2);font-size:12.5px">${sub}</div>${extra || ''}</div></div>`;
    return `<div class="scr">
      ${statusBar()}
      <div class="ab"><span class="ib">${ms('arrow_back')}</span><h1>Guadalajara<small>Cooperativa Guadalajara · bus urbano</small></h1><span class="ib">${ms('star')}</span></div>
      <div class="body">
        <div class="letrero"><div class="co">Guadalajara</div><div class="via">Pueblo Blanco · Cdla. Alegría · Asamblea</div></div>
        <div style="display:flex;gap:8px;margin:10px 0;font-size:13px;color:var(--fg-2)"><span>${ms('schedule')} 05:30–21:30</span><span>${ms('update')} cada 6 min en hora pico</span></div>
        <div class="map" style="height:${H}px;border-radius:16px">${m.svg}</div>
        <div style="display:flex;gap:8px;margin:12px 0 10px"><span class="pill sel">Hacia Asamblea</span><span class="pill">Hacia Pueblo Blanco</span></div>
        ${stop('Pueblo Blanco', 'Llano Grande · inicio', '', true)}
        ${stop('Ciudadela Alegría', 'Llano Grande', `<span class="tag alert" style="margin-top:4px">${ms('groups', true)}Bus lleno · hace 4 min · 6 lo confirman</span>`)}
        ${stop('Comité del Pueblo', 'Av. Eloy Alfaro', '')}
        ${stop('Asamblea Nacional', 'Av. 6 de Diciembre · fin', '', false, true)}
      </div>
    </div>`;
  };

  S.report = () => {
    const W = 340, H = 740;
    const m = mapView('centro', W, H, { zoom: 1.6, stops: true });
    return `<div class="scr">
      <div class="map" style="position:absolute;inset:0">${m.svg}</div>
      ${statusBar(true)}
      <div class="scrim"></div>
      <div class="sheet" style="position:absolute;left:0;right:0;bottom:0;padding:0 16px 22px;z-index:3">
        <div class="grab"></div>
        <h2 class="h" style="font-size:26px;margin:10px 0 2px;font-weight:700">¿Qué pasa en tu bus?</h2>
        <div style="color:var(--fg-2);font-size:13.5px">Elige uno. Lo verán quienes esperan esta línea.</div>
        <div class="row" style="margin-top:6px">${chip('bus_urbano', 'CATAR Marín')}<div class="grow"><div class="t">Carcelén – La Marín</div><div class="st">Parada: El Florón · detectada por GPS</div></div><span style="color:var(--p);font-weight:700">Cambiar</span></div>
        <div class="rgrid" style="margin-top:8px">
          <div class="on">${ms('groups', true)}Bus lleno</div>
          <div>${ms('schedule', true)}Demora</div>
          <div>${ms('alt_route', true)}Desvío</div>
          <div>${ms('shield', true)}Inseguridad</div>
          <div>${ms('directions_bus', true)}Bus pasó</div>
          <div>${ms('more_horiz', true)}Otro</div>
        </div>
        <div style="display:flex;gap:8px;align-items:center;margin:14px 0;font-size:13px;color:var(--fg-2)">${ms('lock')}Es anónimo y se borra solo en 30 minutos.</div>
        <div class="btn red">${ms('send', true)}Publicar aviso</div>
      </div>
    </div>`;
  };

  S.planner = () => `<div class="scr">
    ${statusBar()}
    <div class="ab" style="padding-left:16px"><h1>Planificar</h1></div>
    <div class="body">
      <div class="sec" style="margin-top:4px">Mis lugares</div>
      <div style="display:flex;gap:8px"><span class="pill sel">${ms('home', true)}Casa</span><span class="pill sel">${ms('school', true)}U</span><span class="pill">${ms('add')}Trabajo</span></div>
      <div class="sec">Tu semana</div>
      <div class="card best">
        <div style="font-weight:700">Casa → U</div>
        <div class="meta">Lun a vie · llegar a las 07:00</div>
        <div style="display:flex;align-items:baseline;gap:8px;margin:10px 0 4px"><span class="num" style="font-size:34px;font-weight:700">Sal a las 06:24</span></div>
        <div class="legs" style="margin:6px 0">${walk(3)}${sep}${chip('metro', 'L1')}${sep}${walk(2)}${sep}${chip('ecovia', 'E1')}</div>
        <div style="display:flex;gap:6px;flex-wrap:wrap"><span class="tag sun">${ms('notifications', true)}Aviso 10 min antes</span><span class="tag warn">$0,80</span></div>
      </div>
      <div class="card">
        <div style="font-weight:700">U → Casa</div>
        <div class="meta">Lun a vie · salir a las 17:30</div>
        <div class="legs" style="margin:8px 0 0">${walk(4)}${sep}${chip('ecovia', 'E1')}${sep}${walk(1)}</div>
      </div>
      <div class="card">
        <div style="font-weight:700">Casa → Pasantía</div>
        <div class="meta">Sábados · llegar a las 08:30</div>
        <div class="legs" style="margin:8px 0 0">${walk(5)}${sep}${chip('trolebus', 'C1')}</div>
      </div>
    </div>
    <div style="padding:6px 16px 12px"><div class="btn tonal">${ms('add')}Nuevo viaje frecuente</div></div>
    ${nav('Planificar')}
  </div>`;

  S.profile = () => `<div class="scr">
    ${statusBar()}
    <div class="ab" style="padding-left:16px"><h1>Perfil</h1></div>
    <div class="body">
      <div class="card" style="display:flex;gap:14px;align-items:center">
        <span style="width:52px;height:52px;border-radius:26px;background:var(--pc);color:var(--on-pc);display:grid;place-items:center">${ms('person', true)}</span>
        <div><div style="font-weight:700">Pasajero anónimo</div><div class="meta">Sin correo ni contraseña</div></div>
      </div>
      <div style="display:flex;gap:10px;margin-bottom:6px">
        <div class="card" style="flex:1;margin:0"><div class="num" style="font-size:30px;font-weight:700">7</div><div class="meta">avisos esta semana</div></div>
        <div class="card" style="flex:1;margin:0"><div class="num" style="font-size:30px;font-weight:700">23</div><div class="meta">personas los confirmaron</div></div>
      </div>
      <div class="sec">Preferencias</div>
      <div class="row">${ms('dark_mode')}<div class="grow"><div class="t">Tema oscuro</div><div class="st">Sigue al sistema</div></div><span class="switch on"></span></div>
      <div class="row">${ms('school')}<div class="grow"><div class="t">Tarifa reducida</div><div class="st">Precios de estudiante</div></div><span class="switch on"></span></div>
      <div class="row">${ms('text_increase')}<div class="grow"><div class="t">Texto grande</div><div class="st">Hasta 200 %</div></div>${ms('chevron_right')}</div>
      <div class="sec">Datos</div>
      <div class="row">${ms('dataset')}<div class="grow"><div class="t">Fuentes de datos</div><div class="st">OpenStreetMap, Municipio de Quito</div></div>${ms('chevron_right')}</div>
      <div class="row">${ms('privacy_tip')}<div class="grow"><div class="t">Privacidad</div><div class="st">Tu ubicación no sale del teléfono</div></div>${ms('chevron_right')}</div>
    </div>
    ${nav('Perfil')}
  </div>`;

  const CAPTIONS = {
    home: ['Mapa', 'Líneas reales del dataset y avisos de la comunidad en vivo.'],
    search: ['Buscar', 'Origen, destino, hora y tarifa reducida en una sola pantalla.'],
    results: ['Resultados', 'Tres criterios: más rápida, menos buses, más barata.'],
    itinerary: ['Itinerario', 'Paso a paso, con los avisos de cada línea en el camino.'],
    trip: ['Modo viaje', 'Te dice dónde bajarte y te avisa una parada antes.'],
    lines: ['Líneas', 'Buscas por la cooperativa que ves en el bus.'],
    line: ['Detalle de línea', 'El letrero, el recorrido, el horario y los avisos por parada.'],
    report: ['Reportar', 'Dos toques, anónimo y con caducidad de 30 min.'],
    planner: ['Planificar', 'Viajes de la semana con hora de salida calculada.'],
    profile: ['Perfil (tema oscuro)', 'Sin cuenta: la app usa un ID anónimo.'],
  };

  function render(el) {
    const name = el.getAttribute('data-screen');
    if (!S[name]) return;
    if (name === 'profile' && !el.classList.contains('light')) el.classList.add('dark');
    el.innerHTML = S[name]();
    el.setAttribute('role', 'img');
    el.setAttribute('aria-label', 'Pantalla ' + CAPTIONS[name][0] + ': ' + CAPTIONS[name][1]);
  }

  window.UIO = {
    screens: Object.keys(S),
    captions: CAPTIONS,
    mapView,
    renderAll(root) {
      (root || document).querySelectorAll('.phone[data-screen]').forEach(render);
    },
  };
})();
