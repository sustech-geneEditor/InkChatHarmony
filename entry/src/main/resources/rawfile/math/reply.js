'use strict';
// The only input is structured display data. Never parse answer text as HTML or a URL.
window.inkRender = function (pieces) {
  const box = document.getElementById('reply');
  if (!box || !window.katex || !document.querySelector('link[href="katex.min.css"]')?.sheet) return 0;
  let previous = [];
  if (box.childNodes.length) previous = Array.from(box.childNodes);
  const fragment = document.createDocumentFragment();
  let strong = false;
  let lineStart = true;
  let heading = false;
  let count = 0;
  function element(tag, value) {
    const node = document.createElement(tag);
    node.textContent = value;
    return node;
  }
  function plain(text) {
    const lines = text.split('\n');
    lines.forEach((line, index) => {
      if (index) {
        fragment.append('\n');
        lineStart = true;
        heading = false;
        strong = false;
      }
      if (lineStart) {
        heading = /^#{1,6} +/.test(line);
        line = line.replace(/^#{1,6} +/, '').replace(/^[-*+] +/, '• ');
      }
      if (!line) return;
      lineStart = false;
      line.split('**').forEach((part, i) => {
        if (i) strong = !strong;
        if (!part) return;
        const span = element(strong ? 'strong' : 'span', part);
        if (heading) span.className = 'heading';
        fragment.append(span);
      });
    });
  }
  const reusable = previous.filter(node => node.classList?.contains('equation'));
  for (let i = 0; i < pieces.length; i++) {
    const p = pieces[i];
    if (p.kind === 'text') {
      let text = p.text;
      if (pieces[i - 1]?.kind === 'display' && /^\r?\n/.test(text)) {
        text = text.replace(/^\r?\n/, '');
        lineStart = true;
        heading = strong = false;
      }
      plain(text);
      continue;
    }
    lineStart = false;
    if ((p.kind === 'cite' || p.kind === 'file') && Number.isSafeInteger(p.source) && p.source >= 0) {
      const link = element('a', p.text);
      link.href = (p.kind === 'file' ? 'inkchat-cite://attachment/' : 'inkchat-cite://source/') + p.source;
      fragment.append(link);
    } else if (p.kind === 'pre' || p.kind === 'code') {
      fragment.append(element(p.kind, p.text));
    } else if ((p.kind === 'inline' || p.kind === 'display') && ++count <= 128 && p.text.length <= 4096) {
      const prior = reusable[count - 1];
      if (prior && prior.getAttribute('aria-label') === p.raw) {
        fragment.append(prior);
        continue;
      }
      const node = element('span', '');
      node.className = 'equation ' + p.kind;
      node.setAttribute('aria-label', p.raw);
      try {
        window.katex.render(p.text, node, {
          displayMode: p.kind === 'display', output: 'html', trust: false, throwOnError: true,
          strict: 'ignore', maxExpand: 300, maxSize: 12, globalGroup: false, macros: {}
        });
        fragment.append(node);
      } catch {
        const raw = element(p.kind === 'display' ? 'div' : 'span', p.raw);
        raw.className = 'raw';
        fragment.append(raw);
      }
    } else {
      fragment.append(element('span', p.raw || p.text));
    }
  }
  box.replaceChildren(fragment);
  return 1;
};
