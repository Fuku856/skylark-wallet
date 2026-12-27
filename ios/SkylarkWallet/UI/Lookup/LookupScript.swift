import Foundation

/// 照会の WKWebView に注入する JavaScript（Android 版 LookupScript.kt と同一）。
/// reCAPTCHA のチェックは人が行い、ここでは触らない。トークンの有無だけを確かめ、トークン本体はネイティブへ返さない。
public enum LookupScript {
    public static let resultOk = "ok"
    public static let resultNoForm = "no_form"
    public static let resultNoWidget = "no_widget"
    public static let resultNoToken = "no_token"

    private static let anchorAttr = "data-skylark-anchor"
    private static let challengeAttr = "data-skylark-challenge"
    private static let pageWidthPx: Float = 1024.0
    private static let anchorWidthPx: Float = 304.0
    private static let anchorTargetDp: Float = 300.0
    private static let challengeFill = "0.96"

    public static func fill(code9: String, agree: Bool, viewWidthPt: Float) -> String? {
        guard let split = CodeNormalizer.split(code9) else { return nil }
        let parts = split.map { quote($0) }.joined(separator: ",")
        let scale = formatScale(anchorScale(viewWidthPt: viewWidthPt))
        let agreeJs = agree ? "true" : "false"
        return """
        (function() {
          var f = document.forms['codeform'];
          if (!f) return '\(resultNoForm)';
          var parts = [\(parts)];
          for (var i = 0; i < parts.length; i++) {
            var el = f.elements['code[' + i + ']'];
            if (!el) return '\(resultNoForm)';
            el.value = parts[i];
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          }
          var agree = f.elements['agree'];
          if (agree && \(agreeJs)) {
            agree.checked = true;
            agree.dispatchEvent(new Event('change', { bubbles: true }));
          }
          var w = document.getElementById('charge-recaptcha') || f.querySelector('.g-recaptcha');
          if (!w) return '\(resultNoWidget)';
          try {
            w.setAttribute('\(anchorAttr)', '');
            \(installFit)
            window.__skylarkSetAnchorScale(\(scale));
          } catch (e) {}
          w.scrollIntoView({ block: 'center', inline: 'nearest' });
          return '\(resultOk)';
        })();
        """
    }

    public static func updateAnchorScale(viewWidthPt: Float) -> String {
        "window.__skylarkSetAnchorScale && window.__skylarkSetAnchorScale(\(formatScale(anchorScale(viewWidthPt: viewWidthPt))));"
    }

    public static func anchorScale(viewWidthPt: Float) -> Float {
        let pageScale = viewWidthPt / pageWidthPx
        let maxScale = pageWidthPx * 0.9 / anchorWidthPx
        if pageScale <= 0 || pageScale.isNaN { return maxScale }
        let raw = anchorTargetDp / (anchorWidthPx * pageScale)
        return min(max(raw, 1.0), maxScale)
    }

    private static func formatScale(_ scale: Float) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), scale)
    }

    private static let anchorCss =
        "[\(anchorAttr)]{display:block!important;height:var(--skylark-anchor-h,auto)!important;}" +
        "[\(anchorAttr)]>div{transform:scale(var(--skylark-anchor-scale,1))!important;" +
        "transform-origin:50% 0!important;margin-left:auto!important;margin-right:auto!important;}" +
        "[\(challengeAttr)]>iframe{transform:none!important;}"

    private static let installFit = """
    if (!window.__skylarkFit) {
      window.__skylarkFit = true;
      var style = document.createElement('style');
      style.textContent = \(quote(anchorCss));
      (document.head || document.documentElement).appendChild(style);
      var anchorScale = 1;
      var touched = false;
      window.addEventListener('touchstart', function() { touched = true; }, true);
      var setVar = function(el, name, value) {
        if (el.style.getPropertyValue(name) !== value) el.style.setProperty(name, value);
      };
      var px = function(value) {
        return /px$/.test(value || '') ? parseFloat(value) : NaN;
      };
      var fitAnchor = function() {
        var a = document.querySelector('[\(anchorAttr)]');
        var inner = a && a.firstElementChild;
        while (inner && inner.tagName !== 'DIV') inner = inner.nextElementSibling;
        if (!inner || !inner.offsetWidth || !inner.offsetHeight) return;
        var room = a.clientWidth / inner.offsetWidth;
        var s = Math.max(1, Math.min(anchorScale, room > 0 ? room : anchorScale));
        setVar(a, '--skylark-anchor-scale', s.toFixed(3));
        setVar(a, '--skylark-anchor-h', Math.ceil(inner.offsetHeight * s) + 'px');
        if (!a.__skylarkScrolled) {
          a.__skylarkScrolled = true;
          if (!touched) a.scrollIntoView({ block: 'center', inline: 'nearest' });
        }
      };
      var fitChallenge = function() {
        var frame = document.querySelector('iframe[src*="/recaptcha/"][src*="/bframe"]');
        var box = frame && frame.parentElement;
        var holder = box && box.parentElement;
        if (!holder || holder === document.body || holder === document.documentElement) return;
        if (holder.style.visibility === 'hidden') return;
        var hs = holder.style;
        var w = px(hs.width), h = px(hs.height);
        if (!(w > 0 && h > 0) && hs.width && hs.height) { w = holder.clientWidth; h = holder.clientHeight; }
        if (!(w > 0 && h > 0) && !box.__skylarkFitKey) { w = box.offsetWidth; h = box.offsetHeight; }
        if (!(w > 0 && h > 0)) { w = box.__skylarkFitW; h = box.__skylarkFitH; }
        if (!(w > 0 && h > 0)) return;
        for (var c = holder.firstElementChild; c; c = c.nextElementSibling) {
          if (c === box || c.querySelector('iframe') || c.style.display === 'none') continue;
          if (window.getComputedStyle(c).position === 'absolute') c.style.setProperty('display', 'none', 'important');
        }
        var vv = window.visualViewport;
        var vw = vv ? vv.width : window.innerWidth;
        var vh = vv ? vv.height : window.innerHeight;
        var x = Math.round((vv ? vv.offsetLeft : 0) + vw / 2);
        var y = Math.round((vv ? vv.offsetTop : 0) + vh / 2);
        var s = (Math.min(vw * \(challengeFill) / (w + 2), vh * \(challengeFill) / (h + 2))).toFixed(3);
        var key = [w, h, x, y, s].join(',');
        var st = box.style;
        if (box.__skylarkFitKey === key && box.__skylarkFitCss === st.cssText && holder.__skylarkFitCss === hs.cssText) return;
        box.setAttribute('\(challengeAttr)', '');
        st.setProperty('position', 'fixed', 'important');
        st.setProperty('left', x + 'px', 'important');
        st.setProperty('top', y + 'px', 'important');
        st.setProperty('width', w + 'px', 'important');
        st.setProperty('height', h + 'px', 'important');
        st.setProperty('margin', '0', 'important');
        st.setProperty('box-sizing', 'content-box', 'important');
        st.setProperty('transform-origin', '50% 50%', 'important');
        st.setProperty('transform', 'translate(-50%, -50%) scale(' + s + ')', 'important');
        st.setProperty('background-color', '#fff', 'important');
        st.setProperty('border', '1px solid #ccc', 'important');
        st.setProperty('box-shadow', 'rgba(0, 0, 0, 0.2) 2px 2px 3px', 'important');
        hs.setProperty('background-color', 'transparent', 'important');
        hs.setProperty('border-color', 'transparent', 'important');
        hs.setProperty('box-shadow', 'none', 'important');
        var r = box.getBoundingClientRect();
        var dx = x - (r.left + r.right) / 2, dy = y - (r.top + r.bottom) / 2;
        if (Math.abs(dx) > 1 || Math.abs(dy) > 1) {
          st.setProperty('left', Math.round(x + dx) + 'px', 'important');
          st.setProperty('top', Math.round(y + dy) + 'px', 'important');
        }
        box.__skylarkFitKey = key;
        box.__skylarkFitW = w;
        box.__skylarkFitH = h;
        box.__skylarkFitCss = st.cssText;
        holder.__skylarkFitCss = hs.cssText;
      };
      var queued = false;
      var queue = function() {
        if (queued) return;
        queued = true;
        window.requestAnimationFrame(function() {
          queued = false;
          try { fitAnchor(); } catch (e) {}
          try { fitChallenge(); } catch (e) {}
        });
      };
      window.__skylarkSetAnchorScale = function(s) {
        anchorScale = s;
        queue();
      };
      new MutationObserver(queue).observe(document.body || document.documentElement, {
        childList: true, subtree: true, attributes: true, attributeFilter: ['style']
      });
      if (window.visualViewport) {
        window.visualViewport.addEventListener('resize', queue);
        window.visualViewport.addEventListener('scroll', queue);
      }
      window.addEventListener('resize', queue);
      queue();
    }
    """

    public static let tokenReady = """
    (function() {
      var t = document.getElementById('g-recaptcha-response');
      return !!(t && t.value);
    })();
    """

    public static let submit = """
    (function() {
      var f = document.forms['codeform'];
      if (!f) return '\(resultNoForm)';
      var t = document.getElementById('g-recaptcha-response');
      if (!t || !t.value) return '\(resultNoToken)';
      var h = document.getElementById('g-recaptcha-response-input');
      if (h) h.value = t.value;
      var b = f.querySelector('input[type=submit], button[type=submit]');
      if (!b) return '\(resultNoForm)';
      b.click();
      return '\(resultOk)';
    })();
    """

    public static let outerHtml = "document.documentElement.outerHTML"

    /// 文字列を安全な JS 文字列リテラルへ変換する。
    public static func quote(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let arrayJson = String(data: data, encoding: .utf8),
              arrayJson.count >= 2
        else { return "\"\"" }
        return String(arrayJson.dropFirst().dropLast())
    }
}
