package demo;

/** Pagina HTML de inicio (comun a vulnerable y fixed; solo cambian los textos). */
final class Landing {
    private Landing() {}

    static String page(String titulo, String estado, int port, String descripcion, String ataque, String cuerpo) {
        String color = "VULNERABLE".equals(estado) ? "#c0392b" : "#1e8449";
        return "<!doctype html><html lang=\"es\"><head><meta charset=\"utf-8\">\n"
            + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\n"
            + "<title>" + titulo + " — " + estado + "</title>\n"
            + "<style>\n"
            + " body{font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:720px;margin:2rem auto;padding:0 1rem;line-height:1.5;color:#222}\n"
            + " .badge{display:inline-block;background:" + color + ";color:#fff;padding:.2rem .6rem;border-radius:.3rem;font-weight:700;font-size:.85rem}\n"
            + " code{background:#f4f4f4;padding:.1rem .3rem;border-radius:.2rem;font-size:.9em}\n"
            + " li{margin:.4rem 0} a{color:#2563eb} .nota{color:#666;font-size:.9rem;margin-top:2rem}\n"
            + " form{border:1px solid #ddd;border-radius:.4rem;padding:.6rem 1rem;margin:.6rem 0} input{margin:.2rem 0;padding:.2rem}\n"
            + "</style></head><body>\n"
            + "<h1>" + titulo + "</h1>\n"
            + "<p><span class=\"badge\">" + estado + "</span> &nbsp; puerto " + port + "</p>\n"
            + "<p>" + descripcion + "</p>\n"
            + "<h3>El ataque</h3><p>" + ataque + "</p>\n"
            + "<h3>Prueba en el navegador</h3>" + cuerpo + "\n"
            + "<p class=\"nota\">Estos endpoints son una API JSON. Desde la terminal: <code>./attack.sh</code>.\n"
            + "Compara esta version con la otra (vulnerable vs. corregida) y mira la diferencia en la respuesta.</p>\n"
            + "</body></html>";
    }

    /** Lista de enlaces: pares {texto, href}. */
    static String links(String[][] items) {
        StringBuilder sb = new StringBuilder("<ul>");
        for (String[] e : items) {
            sb.append("<li><a href=\"").append(e[1]).append("\">").append(e[0]).append("</a> <code>")
              .append(e[1]).append("</code></li>");
        }
        return sb.append("</ul>").toString();
    }

    /** Formulario POST: campos {nombre, valor}. */
    static String form(String action, String[][] fields, String boton) {
        StringBuilder sb = new StringBuilder("<form method=\"post\" action=\"" + action + "\">");
        for (String[] f : fields) {
            sb.append("<div><label>").append(f[0]).append(": <input name=\"").append(f[0])
              .append("\" value=\"").append(f[1].replace("\"", "&quot;")).append("\"></label></div>");
        }
        return sb.append("<button type=\"submit\">").append(boton).append("</button></form>").toString();
    }

    /**
     * Ataque de fuerza bruta desde el navegador: un script envia intentos de login seguidos
     * y escribe cada respuesta en un registro, hasta que se pulsa "Detener".
     * La contrasena correcta va en la posicion 12 de la lista.
     */
    static String bruteForce(String action, String username, String correctPassword) {
        return """
            <div class="bf">
              <p><b>Fuerza bruta automatica</b> contra <code>__USER__</code>: un intento cada
              <input id="bfMs" type="number" value="300" min="50" step="50" style="width:5rem"> ms.
              La contrasena correcta es el intento n.&ordm; 12.</p>
              <button id="bfStart" type="button">Iniciar ataque</button>
              <button id="bfStop" type="button" disabled>Detener</button>
              <button id="bfClear" type="button">Limpiar</button>
              <p id="bfStats">Enviados: 0 | 401 procesados: 0 | 429 bloqueados: 0 | 200 aceptados: 0</p>
              <pre id="bfLog"></pre>
            </div>
            <style>
              .bf{border:1px solid #ddd;border-radius:.4rem;padding:.6rem 1rem;margin:.6rem 0}
              .bf button{margin-right:.4rem;padding:.3rem .7rem}
              #bfLog{background:#111;color:#ddd;padding:.6rem;border-radius:.3rem;height:18rem;overflow:auto;font-size:.85rem;margin:0}
              #bfLog .s401{color:#f6a716} #bfLog .s429{color:#5dade2} #bfLog .s200{color:#58d68d;font-weight:700} #bfLog .serr{color:#ec7063}
            </style>
            <script>
            (function () {
              var ACTION = "__ACTION__", USER = "__USER__", CORRECT = "__CORRECT__";
              var n = 0, timer = null, busy = false, c = {401: 0, 429: 0, 200: 0};
              var log = document.getElementById("bfLog"), stats = document.getElementById("bfStats");
              var bStart = document.getElementById("bfStart"), bStop = document.getElementById("bfStop");
              function line(cls, text) {
                var s = document.createElement("div");
                s.className = cls; s.textContent = text;
                log.appendChild(s);
                while (log.childNodes.length > 500) log.removeChild(log.firstChild);
                log.scrollTop = log.scrollHeight;
              }
              function show() {
                stats.textContent = "Enviados: " + n + " | 401 procesados: " + c[401]
                  + " | 429 bloqueados: " + c[429] + " | 200 aceptados: " + c[200];
              }
              function stop(cls, msg) {
                clearInterval(timer); timer = null;
                bStart.disabled = false; bStop.disabled = true;
                line(cls, msg);
              }
              function attempt() {
                if (busy) return;
                busy = true; n++;
                var i = n, pwd = (i === 12) ? CORRECT : "guess-" + i;
                var body = "username=" + encodeURIComponent(USER) + "&password=" + encodeURIComponent(pwd);
                fetch(ACTION, {method: "POST", headers: {"Content-Type": "application/x-www-form-urlencoded"}, body: body})
                  .then(function (r) { return r.text().then(function (t) { return {r: r, t: t}; }); })
                  .then(function (x) {
                    var st = x.r.status, retry = x.r.headers.get("Retry-After");
                    if (c[st] !== undefined) c[st]++;
                    line("s" + st, "#" + i + "  " + pwd + "  ->  HTTP " + st
                      + (retry ? "  (Retry-After: " + retry + " s)" : "") + "  " + x.t);
                    show();
                    if (st === 200) stop("s200", ">>> CONTRASENA ENCONTRADA en el intento " + i + ": " + pwd);
                  })
                  .catch(function (e) { line("serr", "#" + i + "  error de red: " + e); })
                  .finally(function () { busy = false; });
              }
              bStart.onclick = function () {
                var ms = Math.max(50, parseInt(document.getElementById("bfMs").value, 10) || 300);
                bStart.disabled = true; bStop.disabled = false;
                attempt(); timer = setInterval(attempt, ms);
              };
              bStop.onclick = function () { stop("serr", "-- detenido por el usuario --"); };
              document.getElementById("bfClear").onclick = function () {
                log.textContent = ""; n = 0; c = {401: 0, 429: 0, 200: 0}; show();
              };
            })();
            </script>
            """.replace("__ACTION__", action).replace("__USER__", username).replace("__CORRECT__", correctPassword);
    }
}
