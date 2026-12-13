import Foundation

/// 登录页自动填表。
///
/// 只填，不提交。正方有失败锁定（页面里 `dlsbsdsj = 5`，错 5 次锁），
/// 替用户点登录只会把事情搞复杂。填好以后他自己看一眼，点一下按钮。
///
/// 走的是「往 DOM 里塞值让页面自己的 JS 去提交」这条路，不碰 RSA 加密和 csrftoken —
/// 那些都在页面脚本里，学校升级登录页也不影响这里。
enum CredentialAutofill {
    static func script(username: String, password: String) -> String {
        """
        (function () {
          var u = \(jsLiteral(username));
          var p = \(jsLiteral(password));
          var tries = 0;

          var timer = setInterval(function () {
            tries++;
            var yhm = document.getElementById('yhm');
            var mm = document.getElementById('mm');

            if (yhm && mm) {
              clearInterval(timer);
              if (!yhm.value) {
                yhm.value = u;
                yhm.dispatchEvent(new Event('input', { bubbles: true }));
              }
              if (!mm.value) {
                mm.value = p;
                mm.setAttribute('type', 'password');
                mm.dispatchEvent(new Event('input', { bubbles: true }));
                mm.dispatchEvent(new Event('change', { bubbles: true }));
              }
              return;
            }

            if (tries > 16) { clearInterval(timer); }
          }, 250);
        })();
        """
    }

    /// JSONEncoder 编出来的 '"abc"' 就是合法的 JS 字符串字面量，比手写转义靠谱。
    private static func jsLiteral(_ raw: String) -> String {
        guard let data = try? JSONEncoder().encode(raw),
              let literal = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return literal
    }
}
