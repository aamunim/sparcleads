// Minimal offline renderer for .dc.html mockups (print only).
(function () {
  class DCLogic { constructor(p) { this.props = p || {}; this.state = {}; } setState(s) { Object.assign(this.state, s); } forceUpdate() {} }
  const cache = {};
  async function load(name) {
    if (!cache[name]) cache[name] = fetch(name).then(r => r.text());
    return cache[name];
  }
  function parse(raw) {
    const tm = raw.match(/<x-dc>([\s\S]*)<\/x-dc>/);
    const sm = raw.match(/<script type="text\/x-dc"[^>]*>([\s\S]*?)<\/script>/);
    let t = tm ? tm[1] : '';
    t = t.replace(/<sc-for\b/g, '<template data-sc="for"').replace(/<\/sc-for>/g, '</template>')
         .replace(/<sc-if\b/g, '<template data-sc="if"').replace(/<\/sc-if>/g, '</template>');
    const Comp = sm ? new Function('DCLogic', sm[1] + '\n;return Component;')(DCLogic) : null;
    return { t, Comp };
  }
  function lookup(path, scope) {
    path = path.trim();
    if (path === 'true') return true; if (path === 'false') return false;
    if (/^-?\d+(\.\d+)?$/.test(path)) return Number(path);
    if (/^['"].*['"]$/.test(path)) return path.slice(1, -1);
    const parts = path.split('.');
    let v; let found = false;
    for (let i = scope.length - 1; i >= 0; i--) { if (scope[i] && parts[0] in scope[i]) { v = scope[i][parts[0]]; found = true; break; } }
    if (!found) return undefined;
    for (const p of parts.slice(1)) { if (v == null) return undefined; v = v[p]; }
    return v;
  }
  const whole = /^\s*\{\{([^}]+)\}\}\s*$/;
  const interp = (s, scope) => s.replace(/\{\{([^}]+)\}\}/g, (_, p) => { const v = lookup(p, scope); return v == null ? '' : String(v); });
  const camel = (s) => s.replace(/-([a-z])/g, (_, c) => c.toUpperCase());
  const headSeen = new Set();
  async function renderFile(name, props) {
    const { t, Comp } = parse(await load(name));
    const vals = Comp ? new Comp(props).renderVals() : {};
    const tpl = document.createElement('template'); tpl.innerHTML = t;
    const frag = tpl.content;
    for (const h of frag.querySelectorAll('helmet')) {
      for (const el of [...h.children]) { const key = el.outerHTML; if (!headSeen.has(key)) { headSeen.add(key); document.head.appendChild(el.cloneNode(true)); } }
      h.remove();
    }
    await walk(frag, [vals]);
    return frag;
  }
  async function walk(node, scope) {
    for (const child of [...node.childNodes]) {
      if (child.nodeType === 3) { if (child.data.includes('{{')) child.data = interp(child.data, scope); continue; }
      if (child.nodeType !== 1) continue;
      if (child.tagName === 'TEMPLATE' && child.dataset.sc) {
        const kind = child.dataset.sc; const out = document.createDocumentFragment();
        if (kind === 'for') {
          const m = (child.getAttribute('list') || '').match(whole); const list = m ? lookup(m[1], scope) : [];
          const as = child.getAttribute('as') || 'item';
          let i = 0;
          for (const item of (list || [])) { const c = child.content.cloneNode(true); await walk(c, scope.concat([{ [as]: item, $index: i++ }])); out.appendChild(c); }
        } else {
          const m = (child.getAttribute('value') || '').match(whole); const v = m ? lookup(m[1], scope) : false;
          if (v) { const c = child.content.cloneNode(true); await walk(c, scope); out.appendChild(c); }
        }
        child.replaceWith(out); continue;
      }
      if (child.tagName === 'DC-IMPORT') {
        const props = {}; let name = '';
        for (const a of [...child.attributes]) {
          if (a.name === 'name') { name = a.value; continue; }
          if (a.name.startsWith('hint-')) continue;
          const m = a.value.match(whole); props[camel(a.name)] = m ? lookup(m[1], scope) : interp(a.value, scope);
        }
        const frag = await renderFile(name + '.dc.html', props);
        const wrap = document.createElement('div'); wrap.className = 'dc-child'; wrap.appendChild(frag);
        child.replaceWith(wrap); continue;
      }
      for (const a of [...child.attributes]) {
        if (!a.value.includes('{{')) continue;
        if (/^on[A-Z]/.test(a.name) || /^on/.test(a.name)) { child.removeAttribute(a.name); continue; }
        child.setAttribute(a.name, interp(a.value, scope));
      }
      await walk(child, scope);
    }
  }
  window.addEventListener('DOMContentLoaded', async () => {
    try {
      const file = location.pathname.split('/').pop();
      const frag = await renderFile(file, {});
      const x = document.querySelector('x-dc');
      const root = document.createElement('div'); root.id = 'dc-root'; root.appendChild(frag);
      (x || document.body).replaceWith ? x.replaceWith(root) : document.body.appendChild(root);
      await document.fonts.ready;
      window.__dcDone = true;
    } catch (e) { window.__dcError = String(e && e.stack || e); window.__dcDone = true; }
  });
})();
