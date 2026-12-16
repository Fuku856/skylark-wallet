// 照会の WebView に注入するスクリプト（LookupScript）を Rhino で動かすための、最小限の DOM の代わり。
// レイアウトは計算しないので、offsetWidth などの大きさと getBoundingClientRect はテストで与える。
// 入力画面と reCAPTCHA の要素の組み立ては、2026-12 に実際の入力画面で確かめた構造に合わせている
// （チャレンジは body 直下の枠 > 膜・矢印2つ・吹き出し本体 > iframe（width/height 100%））。

var window = this;
var __pending = false;
var __frames = [];
var __observers = [];
var __listeners = {};
var __scrolls = [];

function __notify() {
  if (__observers.length) __pending = true;
}

function Style() {
  this._props = {};
  this._order = [];
}
Style.prototype.setProperty = function(name, value, priority) {
  if (!this._props.hasOwnProperty(name)) this._order.push(name);
  // CSSOM と同じく、優先度なしで書くと !important も上書きする
  this._props[name] = { value: String(value), priority: priority || '' };
  __notify();
};
Style.prototype.getPropertyValue = function(name) {
  return this._props.hasOwnProperty(name) ? this._props[name].value : '';
};
Style.prototype.getPropertyPriority = function(name) {
  return this._props.hasOwnProperty(name) ? this._props[name].priority : '';
};
Object.defineProperty(Style.prototype, 'cssText', {
  get: function() {
    var self = this;
    return this._order.map(function(n) {
      var p = self._props[n];
      return n + ': ' + p.value + (p.priority ? ' !important' : '') + ';';
    }).join(' ');
  }
});
['visibility', 'width', 'height', 'position', 'display', 'left', 'top', 'transform', 'opacity'].forEach(function(name) {
  Object.defineProperty(Style.prototype, name, {
    get: function() { return this.getPropertyValue(name); },
    set: function(value) { this.setProperty(name, value, ''); }
  });
});

function Element(tag, attrs) {
  this.tagName = tag.toUpperCase();
  this.children = [];
  this.parentElement = null;
  this.style = new Style();
  this.offsetWidth = 0;
  this.offsetHeight = 0;
  this.clientWidth = 0;
  this.clientHeight = 0;
  this.computed = {};
  this.rect = null;
  this._attrs = {};
  for (var k in attrs || {}) this._attrs[k] = attrs[k];
}
Element.prototype.appendChild = function(child) {
  child.parentElement = this;
  this.children.push(child);
  __notify();
  return child;
};
Element.prototype.setAttribute = function(name, value) { this._attrs[name] = String(value); };
Element.prototype.getAttribute = function(name) {
  return this._attrs.hasOwnProperty(name) ? this._attrs[name] : null;
};
Object.defineProperty(Element.prototype, 'firstElementChild', {
  get: function() { return this.children[0] || null; }
});
Object.defineProperty(Element.prototype, 'nextElementSibling', {
  get: function() {
    var siblings = this.parentElement ? this.parentElement.children : [];
    return siblings[siblings.indexOf(this) + 1] || null;
  }
});
Element.prototype.matches = function(selector) {
  var m;
  if ((m = /^\[([\w-]+)\]$/.exec(selector))) return this.getAttribute(m[1]) !== null;
  if ((m = /^\.([\w-]+)$/.exec(selector))) return (' ' + (this.getAttribute('class') || '') + ' ').indexOf(' ' + m[1] + ' ') >= 0;
  if ((m = /^(\w+)((?:\[src\*="[^"]*"\])*)$/.exec(selector))) {
    if (this.tagName !== m[1].toUpperCase()) return false;
    var src = this.getAttribute('src') || '';
    var needles = m[2].match(/"[^"]*"/g) || [];
    for (var i = 0; i < needles.length; i++) {
      if (src.indexOf(needles[i].slice(1, -1)) < 0) return false;
    }
    return true;
  }
  throw new Error('unsupported selector: ' + selector);
};
Element.prototype.querySelector = function(selector) {
  for (var i = 0; i < this.children.length; i++) {
    var c = this.children[i];
    if (c.matches(selector)) return c;
    var found = c.querySelector(selector);
    if (found) return found;
  }
  return null;
};
Element.prototype.getBoundingClientRect = function() {
  return this.rect ? this.rect() : { left: 0, top: 0, right: 0, bottom: 0 };
};
Element.prototype.scrollIntoView = function() { __scrolls.push(this); };
Element.prototype.dispatchEvent = function() { return true; };

function Event(type) { this.type = type; }

function MutationObserver(callback) { this.callback = callback; }
MutationObserver.prototype.observe = function() { __observers.push(this); };

var document = new Element('#document');
document.documentElement = document.appendChild(new Element('html'));
document.head = document.documentElement.appendChild(new Element('head'));
document.body = document.documentElement.appendChild(new Element('body'));
document.forms = {};
document.createElement = function(tag) { return new Element(tag); };
document.getElementById = function(id) {
  var walk = function(el) {
    if (el.getAttribute('id') === id) return el;
    for (var i = 0; i < el.children.length; i++) {
      var found = walk(el.children[i]);
      if (found) return found;
    }
    return null;
  };
  return walk(document);
};

window.innerWidth = 1024;
window.innerHeight = 2214;
window.visualViewport = {
  width: 1024, height: 2214, offsetLeft: 0, offsetTop: 0,
  addEventListener: function(type, cb) { (__listeners['visualViewport.' + type] = __listeners['visualViewport.' + type] || []).push(cb); }
};
window.addEventListener = function(type, cb) { (__listeners[type] = __listeners[type] || []).push(cb); };
window.requestAnimationFrame = function(cb) { __frames.push(cb); };
// el.computed に値を入れると、書かれた style と違う計算値（transition の途中など）を返せる
window.getComputedStyle = function(el) {
  return {
    position: el.computed.position || el.style.position || 'static',
    visibility: el.computed.visibility || el.style.visibility || 'visible'
  };
};

/** DOM の変化の通知と requestAnimationFrame を、落ち着くまで回す。回り続けたら例外にする。 */
function __flush() {
  for (var i = 0; i < 50; i++) {
    if (__pending) {
      __pending = false;
      __observers.forEach(function(o) { o.callback([]); });
    } else if (__frames.length) {
      var frames = __frames;
      __frames = [];
      frames.forEach(function(f) { f(); });
    } else {
      return i;
    }
  }
  throw new Error('fit script did not settle');
}

function __fire(type) {
  (__listeners[type] || []).forEach(function(cb) { cb({}); });
}

/** fixed にした吹き出し本体の、画面上の位置を返す。fixed の基準が (offsetX, offsetY) だけずれている状況を作れる。 */
function __fixedRect(el, offsetX, offsetY) {
  return function() {
    var st = el.style;
    var w = parseFloat(st.width) + 2, h = parseFloat(st.height) + 2;
    var m = /scale\(([\d.]+)\)/.exec(st.transform);
    var s = m ? parseFloat(m[1]) : 1;
    var cx = parseFloat(st.left) + offsetX, cy = parseFloat(st.top) + offsetY;
    return { left: cx - w * s / 2, right: cx + w * s / 2, top: cy - h * s / 2, bottom: cy + h * s / 2 };
  };
}

/** 入力画面と、reCAPTCHA が描いた後のチェックボックス・（非表示の）画像チャレンジを組み立てる。 */
function __setupPage(anchorRendered) {
  var form = document.body.appendChild(new Element('form', { name: 'codeform' }));
  form.elements = {};
  for (var i = 0; i < 3; i++) form.elements['code[' + i + ']'] = form.appendChild(new Element('input'));
  form.elements.agree = form.appendChild(new Element('input'));
  document.forms.codeform = form;

  window.__anchor = form.appendChild(new Element('div', { id: 'charge-recaptcha', 'class': 'g-recaptcha' }));
  __anchor.clientWidth = 940;
  window.__anchorInner = __anchor.appendChild(new Element('div'));
  __anchorInner.appendChild(new Element('iframe', { src: 'https://www.google.com/recaptcha/enterprise/anchor?k=x' }));
  if (anchorRendered !== false) {
    __anchorInner.offsetWidth = 304;
    __anchorInner.offsetHeight = 78;
  }

  window.__holder = document.body.appendChild(new Element('div'));
  __holder.style.setProperty('position', 'absolute');
  __holder.style.setProperty('visibility', 'hidden');
  __holder.style.setProperty('top', '-10000px');
  var overlay = __holder.appendChild(new Element('div'));
  overlay.style.setProperty('position', 'fixed');
  window.__arrows = [
    __holder.appendChild(new Element('div', { 'class': 'g-recaptcha-bubble-arrow' })),
    __holder.appendChild(new Element('div', { 'class': 'g-recaptcha-bubble-arrow' }))
  ];
  __arrows.forEach(function(a) { a.style.setProperty('position', 'absolute'); });
  window.__box = __holder.appendChild(new Element('div'));
  __box.style.setProperty('position', 'relative');
  __box.offsetWidth = 300;
  __box.offsetHeight = 150;
  __box.rect = __fixedRect(__box, 0, 0);
  window.__frame = __box.appendChild(new Element('iframe', { src: 'https://www.google.com/recaptcha/enterprise/bframe?k=x' }));
  __pending = false;
}

/** reCAPTCHA が画像チャレンジを表示したときと同じように、外側の枠に表示と大きさを書く。 */
function __showChallenge(width, height) {
  __holder.style.visibility = 'visible';
  __holder.style.opacity = '1';
  __holder.style.width = width;
  __holder.style.height = height;
  __holder.style.top = '1200px';
}
