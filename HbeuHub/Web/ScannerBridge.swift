import Foundation
import WebKit

/// 洗衣机 H5 的扫码入口依赖 `jWeixin.scanQRCode` 和 `ap.scan`，这两个对象只在微信/支付宝 App 里存在。
/// 塞进 WKWebView 就是 undefined，点了没反应或者直接抛异常。
/// 这里在 documentStart 补一套同名 shim，把调用转给原生 AVFoundation 扫码，扫完按原 API 的回调形状还给页面。
enum ScannerBridge {
    static let messageName = "hbeuScan"

    static var userScript: WKUserScript {
        WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }

    /// 扫到结果 / 用户取消时，把值送回去。
    static func deliveryScript(id: String, text: String?) -> String {
        let encodedId = jsEscape(id)
        guard let text else {
            return "window.__hbeuScanAbort && window.__hbeuScanAbort('\(encodedId)');"
        }
        return "window.__hbeuScanDeliver && window.__hbeuScanDeliver('\(encodedId)', '\(jsEscape(text))');"
    }

    private static func jsEscape(_ raw: String) -> String {
        var out = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        out = out.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
        out = out.replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return out
    }

    private static let source = """
    (function () {
      if (window.__hbeuScanReady) { return; }
      window.__hbeuScanReady = true;

      var seq = 0;
      var pending = {};

      function bridge() {
        return !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.hbeuScan);
      }

      function start(kind, opts) {
        var id = 'hbeu-scan-' + (++seq);
        pending[id] = { kind: kind, opts: opts || {} };
        if (!bridge()) {
          settle(id, null, true);
          return id;
        }
        try {
          window.webkit.messageHandlers.hbeuScan.postMessage({ id: id, kind: kind });
        } catch (e) {
          settle(id, null, true);
        }
        return id;
      }

      function settle(id, text, cancelled) {
        var entry = pending[id];
        delete pending[id];
        if (!entry) { return; }

        if (entry.kind === 'alipay') {
          var cb = entry.opts;
          if (typeof cb === 'function') { cb(cancelled ? { error: 11 } : { code: text }); }
          return;
        }

        var o = entry.opts;
        var res = cancelled
          ? { errMsg: 'scanQRCode:fail cancel' }
          : { errMsg: 'scanQRCode:ok', resultStr: text, result: String(text) };
        if (cancelled) {
          if (typeof o.fail === 'function') { o.fail(res); }
        } else if (typeof o.success === 'function') {
          o.success(res);
        }
        if (typeof o.complete === 'function') { o.complete(res); }
      }

      window.__hbeuScanDeliver = function (id, text) { settle(id, text, false); };
      window.__hbeuScanAbort = function (id) { settle(id, null, true); };

      var weixin = window.jWeixin || {};
      weixin.ready = weixin.ready || function (cb) { if (typeof cb === 'function') { cb(); } };
      weixin.error = weixin.error || function () {};
      weixin.config = weixin.config || function () {};
      weixin.checkJsApi = weixin.checkJsApi || function (o) {
        if (o && typeof o.fail === 'function') { o.fail({ errMsg: 'checkJsApi:fail' }); }
      };
      weixin.scanQRCode = function (opts) { start('weixin', opts); };
      window.jWeixin = weixin;

      var alipay = window.ap || {};
      alipay.scan = function (first, second) {
        var cb = typeof first === 'function' ? first : second;
        start('alipay', cb);
      };
      window.ap = alipay;

      window.HbeuNative = window.HbeuNative || {};
      window.HbeuNative.scan = function (success, fail) {
        return start('weixin', { success: success, fail: fail });
      };
    })();
    """
}
