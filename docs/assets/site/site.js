// The featured download and the chooser use the same release URLs as the list.
const packages = document.querySelectorAll('.packages a');
const choices = document.querySelector('#platforms');
const quick = document.querySelector('#quick');
const ua = navigator.userAgent;
const platform = /Android/.test(ua) ? 'Android'
  : /Windows/.test(ua) ? 'Windows'
  : /Macintosh/.test(ua) && navigator.maxTouchPoints < 2 ? 'macOS'
  : /Linux x86_64/.test(ua) ? 'Linux' : '';

for (const link of packages) {
  choices.append(link.cloneNode(true));
  if (link.querySelector('strong').textContent === platform) {
    quick.href = link.href;
    quick.title = link.querySelector('span').textContent;
  }
}

const menu = document.querySelector('.toggle');
const nav = document.querySelector('#nav');
const chooser = document.querySelector('.chooser button');
function dropdown(button, display) {
  const panel = document.getElementById(button.getAttribute('aria-controls'));
  function set(open) {
    if (button.getAttribute('aria-expanded') === String(open)) return;
    button.setAttribute('aria-expanded', open);
    display(open);
  }
  button.addEventListener('click', () => set(button.getAttribute('aria-expanded') !== 'true'));
  document.addEventListener('click', event => {
    if (!button.contains(event.target)) set(false);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && button.getAttribute('aria-expanded') === 'true') {
      set(false);
      button.focus();
    }
  });
  document.addEventListener('focusin', event => {
    if (event.target !== button && !panel.contains(event.target)) set(false);
  });
}
dropdown(menu, open => {
  nav.classList.toggle('open', open);
  if (open) nav.querySelector('button').focus({ preventScroll: true });
});
dropdown(chooser, open => choices.hidden = !open);

for (const button of document.querySelectorAll('[data-jump]')) {
  button.addEventListener('click', () => {
    const section = document.getElementById(button.dataset.jump);
    section.scrollIntoView();
    section.tabIndex = -1;
    section.focus({ preventScroll: true });
  });
}

const navButtons = nav.querySelectorAll('button');
let activeSection;
function updateNavigation() {
  const current = document.elementFromPoint(innerWidth / 2, innerHeight * .42)?.closest('section');
  if (current === activeSection) return;
  activeSection = current;
  for (const button of navButtons) {
    if (button.dataset.jump === current?.id) button.setAttribute('aria-current', 'location');
    else button.removeAttribute('aria-current');
  }
}
document.addEventListener('scroll', updateNavigation, { passive: true });

const features = document.querySelectorAll('.options button');
for (const button of features) {
  button.addEventListener('click', () => {
    for (const option of features) {
      const selected = option === button;
      const name = option.getAttribute('aria-controls');
      option.setAttribute('aria-expanded', selected);
      document.getElementById(name).hidden = !selected;
      document.querySelector('[data-screen="' + name + '"]').hidden = !selected;
    }
  });
}

const preview = document.querySelector('dialog');
const previewImage = preview.querySelector('img');
for (const button of document.querySelectorAll('[aria-haspopup="dialog"]')) {
  const screenshot = button.querySelector('img');
  button.addEventListener('click', () => {
    previewImage.src = screenshot.currentSrc || screenshot.src;
    previewImage.alt = screenshot.alt;
    preview.showModal();
  });
}
preview.addEventListener('click', () => preview.close());

const fullScript = document.querySelector('.full-script');
const fold = fullScript.querySelector('.fold');
// A direct link to /ru/ or /en/ has a fixed initial language.
// The root page follows the browser until the visitor chooses a language.
const pageLanguage = document.documentElement.dataset.locale;
const sourceLanguage = document.documentElement.lang;
const otherLanguage = sourceLanguage === 'ru' ? 'en' : 'ru';
const languageButton = document.querySelector('#language');
const languages = document.querySelector('#languages');
const options = [...languages.querySelectorAll('button')];
const supported = options.map(option => option.lang);
const translations = [];
for (const [suffix, attribute] of [
  ['', null], ['-label', 'aria-label'], ['-alt', 'alt'], ['-title', 'title'], ['-content', 'content']
]) {
  const field = 'data-' + otherLanguage + suffix;
  for (const node of document.querySelectorAll('[' + field + ']')) {
    const original = attribute ? node.getAttribute(attribute) : node.textContent;
    translations.push({ node, attribute, [sourceLanguage]: original, [otherLanguage]: node.getAttribute(field) });
  }
}

const languageKey = 'patronus.language';
let selected;
try { selected = localStorage.getItem(languageKey) } catch {}
if (!supported.includes(selected)) selected = null;

function browserLanguage() {
  const priorities = navigator.languages?.length ? navigator.languages : [navigator.language];
  return priorities.map(tag => tag.toLowerCase().split(/[-_]/)[0])
    .find(lang => supported.includes(lang)) || 'en';
}
function localize(ru, en) {
  return document.documentElement.lang === 'ru' ? ru : en;
}
function updateFoldLabel() {
  const folded = fullScript.classList.contains('folded');
  fold.querySelector('span').textContent = folded
    ? localize('Показать все 319 строк', 'Show all 319 lines')
    : localize('Свернуть', 'Collapse');
}
function setLanguage(lang) {
  const previous = document.documentElement.lang;
  document.documentElement.lang = lang;
  for (const entry of translations) {
    if (entry.attribute) entry.node.setAttribute(entry.attribute, entry[lang]);
    else entry.node.textContent = entry[lang];
  }
  if (pageLanguage && lang !== previous && location.protocol !== 'file:') {
    const target = document.querySelector('link[hreflang="' + lang + '"]').href;
    document.querySelector('link[rel="canonical"]').href = target;
    document.querySelector('meta[property="og:url"]').content = target;
    history.replaceState(null, '', '../' + lang + '/' + location.search + location.hash);
  }
  for (const option of options) option.setAttribute('aria-pressed', option.lang === lang);
  for (const link of document.querySelectorAll('a[href*="/docs/"]')) {
    link.href = link.href.replace(/\/docs\/(ru|en)\//, '/docs/' + lang + '/');
  }
  if (platform) quick.querySelector('span').textContent = localize('Скачать для ', 'Download for ') + platform;
  for (const button of document.querySelectorAll('[aria-haspopup="dialog"]')) {
    button.setAttribute('aria-label', localize('Увеличить. ', 'Enlarge. ') + button.querySelector('img').alt);
  }
  updateFoldLabel();
  for (const status of document.querySelectorAll('.copy-status')) status.textContent = '';
}
setLanguage(pageLanguage || selected || browserLanguage());
window.addEventListener('languagechange', () => {
  if (!pageLanguage && !selected) setLanguage(browserLanguage());
});
dropdown(languageButton, open => languages.hidden = !open);
languageButton.addEventListener('keydown', event => {
  if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
  event.preventDefault();
  if (languages.hidden) languageButton.click();
  languages.querySelector('[aria-pressed=true]').focus();
});
for (const [i, option] of options.entries()) {
  option.addEventListener('click', () => {
    selected = option.lang;
    try { localStorage.setItem(languageKey, selected) } catch {}
    setLanguage(selected);
    languageButton.focus({ preventScroll: true });
  });
  option.addEventListener('keydown', event => {
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
    event.preventDefault();
    const step = event.key === 'ArrowDown' ? 1 : -1;
    options[(i + step + options.length) % options.length].focus();
  });
}

function setExpanded(expanded) {
  fullScript.classList.toggle('folded', !expanded);
  fold.setAttribute('aria-expanded', expanded);
  updateFoldLabel();
  fullScript.querySelector('pre').scrollTop = 0;
}
fold.addEventListener('click', () => setExpanded(fullScript.classList.contains('folded')));

for (const block of document.querySelectorAll('.code-block')) {
  const code = block.querySelector('code');
  const copy = block.querySelector('.code-head');
  const statusText = copy.querySelector('.copy-status');
  const icon = copy.querySelector('img');
  const copyIcon = icon.src;
  const checkedIcon = new URL('checked.svg', copyIcon).href;
  let copyTimer;
  async function copyScript() {
    let copied = false;
    try {
      await navigator.clipboard.writeText(code.textContent);
      copied = true;
    } catch {
      if (block.classList.contains('folded')) setExpanded(true);
      const selection = window.getSelection();
      selection.selectAllChildren(code);
      try { copied = document.execCommand('copy'); } catch {}
      if (copied) selection.removeAllRanges();
    }
    clearTimeout(copyTimer);
    statusText.textContent = copied ? localize('Скопировано', 'Copied')
      : localize('Скопируйте выделенный код', 'Copy the selected code');
    icon.src = copied ? checkedIcon : copyIcon;
    copyTimer = setTimeout(() => {
      statusText.textContent = '';
      icon.src = copyIcon;
    }, copied ? 1500 : 4000);
  }
  copy.addEventListener('click', copyScript);
  code.parentElement.addEventListener('click', () => {
    if (window.getSelection().isCollapsed) copyScript();
  });
}

// client/shaders/continuousCorners.glsl: F(x) + F(y) = 1.
// Invert F along each axis and mirror a single corner around the rectangle.
function continuousPath(width, height, radius) {
  const r = Math.min(radius, width / 2, height / 2);
  if (!r) return 'none';
  const sx = Math.min(1.7 * r, width / 2);
  const sy = Math.min(1.7 * r, height / 2);
  function inset(span, value) {
    if (value === 0) return span;
    if (value === 1) return 0;
    const extra = span / r - 1;
    let lo = 0, hi = 1;
    for (let i = 0; i < 15; i++) {
      const u = (lo + hi) / 2;
      const f = u ** 3 / (u + 2 * extra * (1 - u));
      if (f < value) lo = u;
      else hi = u;
    }
    return span * (1 - (lo + hi) / 2);
  }

  const points = [[], [], [], []];
  const steps = 24;
  for (let i = 0; i <= steps; i++) {
    const t = i ** 3 / (i ** 3 + (steps - i) ** 3);
    const x = inset(sx, t);
    const y = inset(sy, 1 - t);
    points[0].push([width - x, y]);
    points[1].unshift([width - x, height - y]);
    points[2].push([x, height - y]);
    points[3].unshift([x, y]);
  }
  return 'polygon(' + points.flat().map(([x, y]) => x.toFixed(2) + 'px ' + y.toFixed(2) + 'px').join(',') + ')';
}
const corners = new ResizeObserver(entries => {
  for (const { target, borderBoxSize } of entries) {
    const box = borderBoxSize?.[0];
    const w = box?.inlineSize ?? target.offsetWidth;
    const h = box?.blockSize ?? target.offsetHeight;
    if (!w || !h) continue;
    const radius = parseFloat(getComputedStyle(target).borderTopLeftRadius);
    target.style.clipPath = continuousPath(w, h, radius);
  }
});
const surfaces = '.action, .bezel, .bezel img, .choice-list, .choice-list a, #languages, #languages button, .code-block, .code-wrap, .bubble, dialog img';
document.querySelectorAll(surfaces).forEach(element => corners.observe(element));

const observer = new IntersectionObserver(entries => {
  for (const entry of entries) {
    if (entry.isIntersecting) {
      entry.target.classList.add('shown');
      if (!entry.target.classList.contains('route')) observer.unobserve(entry.target);
    } else if (entry.target.classList.contains('route')) {
      entry.target.classList.remove('shown');
    }
  }
});
for (const section of document.querySelectorAll('.section, .route, .code-block')) {
  section.classList.add('reveal');
  observer.observe(section);
}

// Each side is a twisting sheet of fine strands. The mesh stays on the GPU;
// position, perspective, travelling glints and the pointer wake evolve with time.
function waveRenderer(gl) {
  function shader(type, source) {
    const part = gl.createShader(type);
    gl.shaderSource(part, source);
    gl.compileShader(part);
    if (!gl.getShaderParameter(part, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(part));
    return part;
  }
  const program = gl.createProgram();
  gl.attachShader(program, shader(gl.VERTEX_SHADER, `
    attribute vec4 strand;     // path position, cross section, strip edge, seed
    attribute vec3 brush;      // diameter, brightness, particle speed
    uniform vec2 size;
    uniform vec3 cursor;
    uniform float span, time, side, density;
    varying vec3 light;
    varying float edge;

    void main() {
      float seed = strand.w;
      float v = strand.y;
      float t = time * (side > 0. ? .94 : 1.) + side * 1.17;
      bool point = brush.z > 0.;
      float u = point ? fract(strand.x + time * brush.z) : strand.x;
      float x = u * span;
      float envelope = 1. - smoothstep(.46, .97, u);

      // Rotate the cross section, then project its folds onto the screen.
      float phase = 5.25*u - 1.17*t + .42*sin(4.*u + .67*t);
      float angle = 4.35*u - .87*t + .85*v + .36*cos(phase);
      float center = .378 + .194*smoothstep(.04,.77,u)
                   + .107*sin(phase) + .035*cos(8.*u - .81*t + side);
      float z = v * sin(angle);
      float depth = 1. / (1. - .18*z);
      float surface = .168*v*cos(angle) + .037*sin(3.*v + phase - .4*t)
                    + .018*cos(5.2*v - 8.*u + .75*t);
      float y = center + surface * depth;
      y += .12*smoothstep(.49,.85,u);
      if (point) y += (seed - .5) * (.021 + .098*v*v);

      // Bending is local to the pointer, with a different lag at each depth.
      float sx = side < 0. ? x : size.x - x;
      vec2 delta = (cursor.xy - vec2(sx, y * size.y)) / min(span, size.y);
      float near = exp(-6.*dot(delta,delta)) * cursor.z;
      y += near * (delta.y * .64 + .032*sin(13.*delta.x + 3.*z - 4.1*t));
      float band = .5 + .5*cos(14.*u - 3.7*t + 1.8*v + z);
      float pulse = band * band * band;
      float spark = pow(max(0., cos(26.*u - 6.*t + 20.*seed)), 8.);
      float gain = (.6 + .58*depth*depth) * (.6 + .72*pulse + .35*spark + .62*near);
      float width = brush.x * depth * clamp(size.y / 640., .66, 1.2);
      float diameter = max(width, 2.1 / density);
      edge = strand.z;
      float strength = brush.y * gain * envelope * width / diameter;
      if (point) strength *= (1. + 2.4*spark) * smoothstep(0., .018, u);
      vec3 hue = side < 0. ? vec3(0.,.77,.86) : vec3(0.,.94,.59);
      hue = mix(hue, vec3(.16,1.,.98), .33 + .29*z);
      light = strength * mix(hue, vec3(1.), min(.85, .55*strength + .14*pulse));
      gl_Position = vec4(sx/size.x*2.-1., 1.-2.*y - edge*diameter/size.y, 0., 1.);
      gl_PointSize = diameter * density;
    }`));
  gl.attachShader(program, shader(gl.FRAGMENT_SHADER, `
    precision mediump float;
    varying vec3 light;
    varying float edge;
    uniform bool particles;
    void main() {
      float r = particles ? length(gl_PointCoord * 2. - 1.) : abs(edge);
      float f = max(0., 1. - r*r);
      gl_FragColor = vec4(light * f * f, 1.);
    }`));
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);

  const vertices = [];
  let seed = 41;
  function random() { return (seed = seed * 16807 % 2147483647) / 2147483647 }
  function filament(v, diameter, opacity) {
    const noise = random();
    // Transparent end vertices join all strands into one triangle strip.
    vertices.push(0, v, -1, noise, diameter, 0, 0);
    for (let i = 0; i <= 148; i++) {
      vertices.push(i/148, v, -1, noise, diameter, opacity, 0,
                    i/148, v,  1, noise, diameter, opacity, 0);
    }
    vertices.push(1, v, 1, noise, diameter, 0, 0);
  }
  for (let i = 0; i < 10; i++) filament(i/4.5-1, 252, .021);
  for (let i = 0; i < 32; i++) filament(i/15.5-1, 52, .022);
  for (let i = 0; i < 120; i++) {
    const v = (i + random())/60 - 1;
    filament(v, 1.04 + random(), .115 + .265*random()**3);
  }
  const strips = vertices.length / 7;
  const points = 1900;
  for (let i = 0; i < points; i++) {
    const size = 1.04 + 2.4*random()**5;
    vertices.push(random(), random()*2-1, 0, random(), size, .17+.43*random(), .17+.35*random());
  }
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(vertices), gl.STATIC_DRAW);
  for (const [name, count, offset] of [['strand', 4, 0], ['brush', 3, 16]]) {
    const id = gl.getAttribLocation(program, name);
    gl.enableVertexAttribArray(id);
    gl.vertexAttribPointer(id, count, gl.FLOAT, false, 28, offset);
  }
  gl.enable(gl.BLEND);
  gl.blendFunc(gl.ONE, gl.ONE);
  const uniforms = {};
  for (const name of ['size','time','cursor','side','span','density','particles'])
    uniforms[name] = gl.getUniformLocation(program, name);

  return ({ width, height, span, time, cursor }) => {
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.uniform2f(uniforms.size, width, height);
    gl.uniform1f(uniforms.time, time);
    gl.uniform1f(uniforms.span, span);
    gl.uniform1f(uniforms.density, gl.drawingBufferHeight / height);
    gl.uniform3f(uniforms.cursor, cursor.x, cursor.y, cursor.strength);
    for (const side of [-1, 1]) {
      gl.uniform1f(uniforms.side, side);
      gl.uniform1i(uniforms.particles, 0);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, strips);
      gl.uniform1i(uniforms.particles, 1);
      gl.drawArrays(gl.POINTS, strips, Math.min(points, Math.round(2.1 * span)));
    }
  };
}

// Keep the folds and pointer response on browsers without WebGL.
function canvasWaves(ctx) {
  return ({ width, height, span, time, cursor }) => {
    ctx.setTransform(ctx.canvas.width / width, 0, 0, ctx.canvas.height / height, 0, 0);
    ctx.clearRect(0, 0, width, height);
    ctx.globalCompositeOperation = 'lighter';
    for (const side of [-1, 1]) {
      const t = time * (side > 0 ? .94 : 1) + side * 1.17;
      const color = side < 0 ? '#00c4dc' : '#00ef96';
      ctx.save();
      if (side > 0) {
        ctx.translate(width, 0);
        ctx.scale(-1, 1);
      }
      const gradient = ctx.createLinearGradient(0, 0, span, 0);
      gradient.addColorStop(0, color);
      gradient.addColorStop(.52, color);
      gradient.addColorStop(.97, color + '00');
      ctx.strokeStyle = ctx.fillStyle = gradient;
      const pointerX = side < 0 ? cursor.x : width - cursor.x;
      const range = Math.min(span, height);
      for (let i = 0; i < 72; i++) {
        const v = i / 35.5 - 1;
        const glint = (time * .27 + i * .618) % 1;
        ctx.beginPath();
        for (let j = 0; j <= 72; j++) {
          const u = j / 72;
          const x = span * u;
          const phase = 5.25*u - 1.17*t + .42*Math.sin(4*u + .67*t);
          const angle = 4.35*u - .87*t + .85*v + .36*Math.cos(phase);
          let y = height * (.375 + .32*u*u + .107*Math.sin(phase)
            + .035*Math.cos(8*u - .81*t + side) + .168*v*Math.cos(angle)
            + .037*Math.sin(3*v + phase - .4*t) + .018*Math.cos(5.2*v - 8*u + .75*t));
          if (cursor.strength > .001) {
            const d = ((pointerX-x)**2 + (cursor.y-y)**2) / range**2;
            y += .54 * cursor.strength * (cursor.y-y) * Math.exp(-6*d);
          }
          ctx.lineTo(x, y);
          if (Math.abs(u - glint) < .007) {
            ctx.globalAlpha = .85;
            ctx.fillRect(x, y, 1.6, 1.6);
          }
        }
        ctx.lineWidth = 1;
        ctx.globalAlpha = .135 + .08 * Math.cos(2*t + i*.4);
        ctx.stroke();
        ctx.globalAlpha = .005;
        ctx.lineWidth = i % 2 ? height * .045 : height * .18;
        ctx.stroke();
      }
      ctx.restore();
    }
  };
}

function startWaves() {
  let canvas = document.querySelector('.light');
  const hero = document.querySelector('.hero');
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const gl = canvas.getContext('webgl', {
    alpha: false, antialias: false, depth: false, powerPreference: 'low-power'
  });
  let draw;
  if (gl) {
    try {
      draw = waveRenderer(gl);
    } catch (error) {
      console.warn(error);
      const fresh = canvas.cloneNode();
      canvas.replaceWith(fresh);
      canvas = fresh;
    }
  }
  if (!draw) draw = canvasWaves(canvas.getContext('2d'));

  const cursor = { x: 0, y: 0, strength: 0 };
  const target = { ...cursor };
  const scene = { cursor, width: 0, height: 0, span: 0, time: 0 };
  let frame, last, visible = false, lost = false;
  function paint(now) {
    const dt = Math.min(.075, (now - last) / 1000);
    if (dt >= .015) {
      last = now;
      scene.time += dt * .4;
      const ease = 1 - Math.exp(-dt * 9);
      for (const key of ['x', 'y', 'strength']) cursor[key] += (target[key] - cursor[key]) * ease;
      draw(scene);
    }
    frame = requestAnimationFrame(paint);
  }
  function update() {
    cancelAnimationFrame(frame);
    if (!visible || lost || document.hidden) return;
    const { width, height } = canvas.getBoundingClientRect();
    const scale = Math.min(devicePixelRatio, 2, Math.sqrt(3200000 / (width * height)));
    const w = Math.round(width * scale), h = Math.round(height * scale);
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }
    scene.width = width;
    scene.height = height;
    scene.span = Math.min(width * .495, (width - canvas.parentElement.clientWidth) / 2 + width * .295);
    last = performance.now();
    draw(scene);
    if (!motion.matches) frame = requestAnimationFrame(paint);
  }
  function track(event) {
    const box = canvas.getBoundingClientRect();
    target.x = event.clientX - box.left;
    target.y = event.clientY - box.top;
    target.strength = 1;
    if (cursor.strength < .01) {
      cursor.x = target.x;
      cursor.y = target.y;
    }
  }
  hero.addEventListener('pointermove', track, { passive: true });
  hero.addEventListener('pointerdown', track, { passive: true });
  hero.addEventListener('pointerup', e => { if (e.pointerType !== 'mouse') target.strength = 0 });
  hero.addEventListener('pointerleave', () => target.strength = 0);
  hero.addEventListener('pointercancel', () => target.strength = 0);
  canvas.addEventListener('webglcontextlost', event => {
    event.preventDefault();
    lost = true;
    update();
  });
  canvas.addEventListener('webglcontextrestored', () => {
    draw = waveRenderer(gl);
    lost = false;
    update();
  });
  new ResizeObserver(update).observe(canvas);
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; update(); }).observe(canvas);
  document.addEventListener('visibilitychange', update);
  motion.addEventListener('change', update);
}
startWaves();
