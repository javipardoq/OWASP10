# demo.ps1 - Lanzador de los ejemplos OWASP Top 10:2025 para Windows (PowerShell 5.1 o superior).
# Equivalente a demo.sh (macOS / Linux). No necesita WSL ni Git Bash.
#
# Uso:
#   .\demo.cmd                 menu interactivo (eliges categoria y lenguaje)
#   .\demo.cmd a05 java        atajo directo
#
# Levanta la version VULNERABLE y la CORREGIDA, espera a que respondan de verdad, muestra
# las URL y lanza el mismo ataque contra cada una. Los servidores quedan corriendo hasta
# que presiones Ctrl-C.
#
# Nota: este archivo usa solo caracteres ASCII (sin acentos) a proposito, para que
# Windows PowerShell 5.1 lo lea bien sin importar la codificacion.

param(
    [string]$Category = '',
    [string]$Language = ''
)

$ErrorActionPreference = 'Stop'

if ($env:OS -ne 'Windows_NT') {
    Write-Host 'Este lanzador es para Windows. En macOS o Linux usa:  ./demo.sh'
    exit 1
}

$ExamplesDir = Join-Path $PSScriptRoot 'examples'
$Languages = @('java', 'node', 'python', 'flutter')
$Cats = @(
    @{ Key = 'a01-access-control';         Title = 'A01 Control de Acceso Roto' },
    @{ Key = 'a02-misconfiguration';       Title = 'A02 Configuracion Incorrecta' },
    @{ Key = 'a03-supply-chain';           Title = 'A03 Cadena de Suministro (SCA, no servidor)' },
    @{ Key = 'a04-crypto';                 Title = 'A04 Fallos Criptograficos' },
    @{ Key = 'a05-injection';              Title = 'A05 Inyeccion' },
    @{ Key = 'a06-insecure-design';        Title = 'A06 Diseno Inseguro' },
    @{ Key = 'a07-authentication';         Title = 'A07 Fallos de Autenticacion' },
    @{ Key = 'a08-integrity';              Title = 'A08 Integridad de Software y Datos' },
    @{ Key = 'a09-logging';                Title = 'A09 Registro y Alertas' },
    @{ Key = 'a10-exceptional-conditions'; Title = 'A10 Condiciones Excepcionales' }
)

# ---------------------------------------------------------------------------------------
# HTTP (HttpClient: no lanza excepcion con 4xx/5xx y funciona igual en PowerShell 5.1 y 7)
# ---------------------------------------------------------------------------------------
Add-Type -AssemblyName System.Net.Http
$script:Http = [System.Net.Http.HttpClient]::new()
$script:Http.Timeout = [TimeSpan]::FromSeconds(20)

function Invoke-Http {
    param(
        [string]$Method = 'GET',
        [Parameter(Mandatory = $true)][string]$Url,
        [hashtable]$Headers = @{},
        [System.Collections.IDictionary]$Form = $null,
        [byte[]]$Bytes = $null,
        [string]$ContentType = 'application/octet-stream'
    )
    $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($Method), $Url)
    foreach ($k in $Headers.Keys) { [void]$req.Headers.TryAddWithoutValidation($k, [string]$Headers[$k]) }
    if ($null -ne $Form) {
        $pairs = @()
        foreach ($k in $Form.Keys) {
            $pairs += ([uri]::EscapeDataString([string]$k) + '=' + [uri]::EscapeDataString([string]$Form[$k]))
        }
        $req.Content = [System.Net.Http.StringContent]::new(($pairs -join '&'), [System.Text.Encoding]::UTF8, 'application/x-www-form-urlencoded')
    } elseif ($null -ne $Bytes) {
        $req.Content = [System.Net.Http.ByteArrayContent]::new($Bytes)
        $req.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::new($ContentType)
    }
    $resp = $script:Http.SendAsync($req).GetAwaiter().GetResult()
    $body = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    $lines = @()
    foreach ($h in $resp.Headers) { $lines += ($h.Key + ': ' + (@($h.Value) -join ', ')) }
    foreach ($h in $resp.Content.Headers) { $lines += ($h.Key + ': ' + (@($h.Value) -join ', ')) }
    return @{ Status = [int]$resp.StatusCode; Body = $body; HeaderLines = $lines }
}

function Test-Http {
    # True si el servidor contesta HTTP (cualquier codigo). Que el puerto acepte conexiones no alcanza.
    param([int]$Port)
    try {
        $c = [System.Net.Http.HttpClient]::new()
        $c.Timeout = [TimeSpan]::FromSeconds(2)
        [void]$c.GetAsync("http://127.0.0.1:$Port/").GetAwaiter().GetResult()
        $c.Dispose()
        return $true
    } catch {
        return $false
    }
}

function Test-PortBusy {
    param([int]$Port)
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $client.Connect('127.0.0.1', $Port)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Get-FreePort {
    # Devuelve el puerto preferido o, si otro programa lo ocupa, el siguiente libre (+100, +200...).
    param([int]$Preferred, [int]$Avoid = 0)
    $p = $Preferred
    for ($i = 0; $i -lt 9; $i++) {
        if (($p -ne $Avoid) -and (-not (Test-PortBusy -Port $p))) { return $p }
        $p += 100
    }
    return $p
}

# ---------------------------------------------------------------------------------------
# Requisitos por lenguaje
# ---------------------------------------------------------------------------------------
function Test-Command {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Get-NativeOutput {
    # Ejecuta un programa y devuelve stdout+stderr como texto, sin que stderr cuente como error.
    param([string]$Exe, [string[]]$Arguments)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        return ((& $Exe @Arguments 2>&1) | Out-String)
    } catch {
        return ''
    } finally {
        $ErrorActionPreference = $old
    }
}

function Assert-Java17 {
    if (-not (Test-Command 'java')) {
        Write-Host "ERROR: no hay 'java' en el PATH. Se necesita JDK 17 o superior."
        Write-Host '       Instalalo con:  winget install EclipseAdoptium.Temurin.17.JDK   (y abre una terminal nueva)'
        return $false
    }
    $out = Get-NativeOutput -Exe 'java' -Arguments @('-version')
    $major = 0
    if ($out -match 'version "(\d+)') { $major = [int]$Matches[1] }
    if ($major -lt 17) {
        Write-Host "ERROR: tu Java es version $major, pero los ejemplos necesitan JDK 17 o superior."
        Write-Host '       Instalalo con:  winget install EclipseAdoptium.Temurin.17.JDK   (y abre una terminal nueva)'
        return $false
    }
    return $true
}

function Get-PythonCommand {
    # Devuelve @{ Exe; Args } o $null. En Windows 'python' puede ser el alias de la Microsoft
    # Store (no es Python de verdad), asi que se comprueba que conteste con su version.
    $candidates = @(
        @{ Exe = 'py';      Args = @('-3') },
        @{ Exe = 'python';  Args = @() },
        @{ Exe = 'python3'; Args = @() }
    )
    foreach ($cand in $candidates) {
        if (-not (Test-Command $cand.Exe)) { continue }
        $out = Get-NativeOutput -Exe $cand.Exe -Arguments (@($cand.Args) + @('--version'))
        if ($out -match 'Python 3\.') { return $cand }
    }
    return $null
}

# ---------------------------------------------------------------------------------------
# Arranque y parada de servidores
# ---------------------------------------------------------------------------------------
$script:Started = @()   # procesos lanzados por este script
$script:Ports = @()     # puertos usados, para limpiar al salir

function Start-Server {
    param([string]$Dir, [string]$Lang, [int]$Port, [string]$Log)
    $env:PORT = "$Port"
    $env:PYTHONUTF8 = '1'            # consola de Windows: evita errores al imprimir acentos
    $env:PYTHONIOENCODING = 'utf-8'
    $exe = ''
    $arguments = @()
    switch ($Lang) {
        'java' {
            $exe = 'cmd.exe'
            $arguments = @('/c', 'mvnw.cmd', '-q', 'spring-boot:run')
        }
        'node' {
            if (-not (Test-Path (Join-Path $Dir 'node_modules'))) {
                Write-Host "  (instalando dependencias de Node en $Dir ...)"
                $inst = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', 'npm', 'install', '--no-audit', '--no-fund') `
                    -WorkingDirectory $Dir -WindowStyle Hidden -Wait -PassThru `
                    -RedirectStandardOutput "$Log.npm" -RedirectStandardError "$Log.npm.err"
                if ($inst.ExitCode -ne 0) { throw "npm install fallo en $Dir (ver $Log.npm.err)" }
            }
            $exe = 'node'
            $arguments = @('app.js')
        }
        'python' {
            $exe = $script:Python.Exe
            $arguments = @($script:Python.Args) + @('-u', 'app.py')
        }
    }
    $proc = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $Dir -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $Log -RedirectStandardError "$Log.err"
    $script:Started += $proc
    return $proc
}

function Wait-Up {
    # 0 = responde, 1 = timeout, 2 = el proceso termino (fallo de arranque)
    param([int]$Port, $Proc, [int]$TimeoutSeconds)
    for ($i = 0; $i -lt $TimeoutSeconds; $i++) {
        if (Test-Http -Port $Port) { return 0 }
        if ($Proc.HasExited) { return 2 }
        Start-Sleep -Seconds 1
    }
    return 1
}

function Stop-Servers {
    foreach ($p in $script:Started) {
        if ($null -ne $p -and -not $p.HasExited) {
            # /T termina tambien los procesos hijos (Maven lanza la JVM de la app como hijo)
            & cmd.exe /c "taskkill /PID $($p.Id) /T /F >NUL 2>&1"
        }
    }
    foreach ($port in $script:Ports) {
        try {
            $conns = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
            foreach ($c in $conns) {
                if ($c.OwningProcess -gt 4) { Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue }
            }
        } catch { }
    }
    $script:Started = @()
}

function Show-LogTail {
    param([string]$Title, [string]$Log)
    Write-Host "--- $Title ($Log) ---"
    foreach ($f in @($Log, "$Log.err")) {
        if (Test-Path $f) { Get-Content $f -Tail 8 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host $_ } }
    }
}

# ---------------------------------------------------------------------------------------
# Ataques (los mismos que hace attack.sh en cada ejemplo; no dependen del lenguaje)
# ---------------------------------------------------------------------------------------
function Get-HexHash {
    param([string]$Algorithm, [string]$Text)
    if ($Algorithm -eq 'MD5') {
        $algo = [System.Security.Cryptography.MD5]::Create()
    } else {
        $algo = [System.Security.Cryptography.SHA1]::Create()
    }
    $bytes = $algo.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Invoke-Attack {
    param([string]$Cat, [int]$Port, [bool]$Fixed)
    $base = "http://127.0.0.1:$Port"
    switch ($Cat) {
        'a01-access-control' {
            Write-Host '== Ataque: IDOR - alice (cuenta 1001) pide la cuenta 1002 de bob =='
            $r = Invoke-Http -Url "$base/accounts/1002" -Headers @{ 'X-User' = 'alice' }
            Write-Host $r.Body
            Write-Host "HTTP $($r.Status)"
            Write-Host 'Vulnerable: devuelve el saldo de bob (200). Fixed: 403 Forbidden.'
        }
        'a02-misconfiguration' {
            Write-Host '== Ataque: provocar un error en /profile y revisar fuga de informacion + CORS =='
            Write-Host "Enviando  GET /profile?id=abc'  (id malformado) con Origin: https://evil.example"
            $r = Invoke-Http -Url "$base/profile?id=abc%27" -Headers @{ 'Origin' = 'https://evil.example' }
            Write-Host "HTTP $($r.Status)"
            $r.HeaderLines | ForEach-Object { Write-Host $_ }
            Write-Host ''
            Write-Host $r.Body
            Write-Host ''
            Write-Host 'Revisa: (1) si el cuerpo trae stack trace / SQL / rutas / versiones => fuga de informacion'
            Write-Host "        (2) si 'Access-Control-Allow-Origin' es '*' o refleja evil.example => CORS permisivo"
        }
        'a04-crypto' {
            $suffix = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
            Write-Host '== Ataque: hashes de password sin sal / reversibles por diccionario =='
            Write-Host 'Registrando dos usuarios distintos con el MISMO password (password123)...'
            $a = Invoke-Http -Method 'POST' -Url "$base/register" -Form ([ordered]@{ username = "victima-a-$suffix"; password = 'password123' })
            $b = Invoke-Http -Method 'POST' -Url "$base/register" -Form ([ordered]@{ username = "victima-b-$suffix"; password = 'password123' })
            $hashA = ($a.Body | ConvertFrom-Json).stored_hash
            $hashB = ($b.Body | ConvertFrom-Json).stored_hash
            Write-Host "hash almacenado A: $hashA"
            Write-Host "hash almacenado B: $hashB"
            if ($hashA -eq $hashB) {
                Write-Host 'SAME=yes  (sin sal: mismo password => mismo hash)'
            } else {
                Write-Host 'SAME=no   (con sal: mismo password => hashes distintos)'
            }
            Write-Host "Intentando revertir el hash con un mini diccionario 'rainbow' (MD5/SHA-1 de passwords comunes)..."
            $crack = 'none'
            $words = @('123456', 'qwerty', 'letmein', 'admin', 'welcome', 'password', 'password123', 'iloveyou', 'abc123')
            foreach ($w in $words) {
                foreach ($algo in @('MD5', 'SHA1')) {
                    if ($crack -eq 'none' -and (Get-HexHash -Algorithm $algo -Text $w) -eq $hashA) {
                        $crack = "$w ($($algo.ToLower()))"
                    }
                }
            }
            if ($crack -eq 'none') {
                Write-Host 'CRACKED=none  (el diccionario no revierte el hash)'
            } else {
                Write-Host "CRACKED=$crack  (password recuperado del hash)"
            }
        }
        'a05-injection' {
            if ($Fixed) {
                Write-Host '== Mismo ataque contra la version corregida =='
            } else {
                Write-Host '== Ataque: inyeccion SQL en el login (bypass de autenticacion) =='
            }
            Write-Host "Enviando  username = admin' --  con cualquier password"
            $r = Invoke-Http -Method 'POST' -Url "$base/login" -Form ([ordered]@{ username = "admin' --"; password = 'x' })
            Write-Host $r.Body
            if ($Fixed) {
                Write-Host "Ahora 'authenticated' debe ser false."
            } else {
                Write-Host "Si 'authenticated' es true sin el password => la inyeccion funciono."
            }
        }
        'a06-insecure-design' {
            Write-Host '== Ataque: transferencia con monto NEGATIVO (abuso de diseno) =='
            Write-Host 'Saldos iniciales:'
            Write-Host (Invoke-Http -Url "$base/balance/alice").Body
            Write-Host (Invoke-Http -Url "$base/balance/bob").Body
            Write-Host 'alice transfiere -500 a bob (en realidad le roba 500 a bob):'
            $r = Invoke-Http -Method 'POST' -Url "$base/transfer" -Form ([ordered]@{ from = 'alice'; to = 'bob'; amount = '-500' })
            Write-Host $r.Body
            Write-Host 'Saldos finales:'
            Write-Host (Invoke-Http -Url "$base/balance/alice").Body
            Write-Host (Invoke-Http -Url "$base/balance/bob").Body
            Write-Host 'Vulnerable: el saldo de alice SUBE y el de bob BAJA. Fixed: se rechaza (monto debe ser positivo).'
        }
        'a07-authentication' {
            Write-Host '== Ataque: fuerza bruta contra /login de alice (20 passwords incorrectos + 1 correcto) =='
            $processed = 0
            $rejected = 0
            for ($i = 1; $i -le 20; $i++) {
                $r = Invoke-Http -Method 'POST' -Url "$base/login" -Form ([ordered]@{ username = 'alice'; password = "guess-$i" })
                if ($r.Status -eq 429) { $rejected++ } else { $processed++ }
            }
            Write-Host "Intentos procesados (401): $processed | rechazados (429): $rejected"
            $final = Invoke-Http -Method 'POST' -Url "$base/login" -Form ([ordered]@{ username = 'alice'; password = 'alice-pass-123' })
            Write-Host "Intento con el password correcto tras la rafaga: HTTP $($final.Status)"
            Write-Host 'Vulnerable: todos se procesan (sin limite). Fixed: tras 5 fallos llegan 429.'
        }
        'a08-integrity' {
            Write-Host "Estado inicial: $((Invoke-Http -Url "$base/pwned").Body)"
            # Flujo Java serializado de una instancia de demo.App$EvilPrefs (SUID 1L, sin campos),
            # armado a mano: equivale a new ObjectOutputStream().writeObject(evil).
            $name = [System.Text.Encoding]::ASCII.GetBytes('demo.App$EvilPrefs')
            [byte[]]$payload = @(0xAC, 0xED, 0x00, 0x05, 0x73, 0x72, 0x00, $name.Length) + $name +
                @(0, 0, 0, 0, 0, 0, 0, 1, 0x02, 0x00, 0x00, 0x78, 0x70)
            Write-Host 'Enviando payload serializado malicioso (application/octet-stream)...'
            $r = Invoke-Http -Method 'POST' -Url "$base/load-prefs" -Bytes $payload -ContentType 'application/octet-stream'
            Write-Host "Respuesta: $($r.Body)"
            Write-Host "Despues del ataque: $((Invoke-Http -Url "$base/pwned").Body)"
        }
        'a09-logging' {
            Write-Host "Atacante: 5 intentos de login fallidos contra 'alice' (password adivinada: DEMO-ONLY-wrong-guess)"
            for ($i = 1; $i -le 5; $i++) {
                $r = Invoke-Http -Method 'POST' -Url "$base/login" -Form ([ordered]@{ username = 'alice'; password = 'DEMO-ONLY-wrong-guess' })
                Write-Host "  intento $i -> HTTP $($r.Status)"
            }
            Write-Host 'Revisa el log del servidor (ruta mas abajo) para ver que quedo registrado.'
        }
        'a10-exceptional-conditions' {
            Write-Host '== Ataque: forzar que el chequeo antifraude lance una excepcion (riskScore no numerico) =='
            Write-Host 'Transferencia de 50000 (normalmente DENEGADA por monto) con riskScore=abc:'
            $r = Invoke-Http -Method 'POST' -Url "$base/transfer" -Form ([ordered]@{ from = 'alice'; to = 'mallory'; amount = '50000'; riskScore = 'abc' })
            Write-Host $r.Body
            if ($r.Body -match '"executed":\s?true') {
                Write-Host 'Resultado: la transferencia SE EJECUTO pese a que el chequeo fallo (fail-open).'
            } else {
                Write-Host 'Resultado: la transferencia NO se ejecuto (fail-closed).'
            }
        }
        default {
            Write-Host "No hay ataque automatico para $Cat en Windows. Mira examples\$Cat\README.md"
        }
    }
}

# ---------------------------------------------------------------------------------------
# Seleccion de categoria y lenguaje
# ---------------------------------------------------------------------------------------
function Get-CategoryLanguages {
    param([string]$Cat)
    $found = @()
    foreach ($l in $Languages) {
        $v = Join-Path (Join-Path (Join-Path $ExamplesDir $Cat) $l) 'vulnerable'
        $f = Join-Path (Join-Path (Join-Path $ExamplesDir $Cat) $l) 'fixed'
        if ((Test-Path $v) -and (Test-Path $f)) { $found += $l }
    }
    return $found
}

function Select-Category {
    Write-Host ''
    Write-Host '=== OWASP Top 10:2025 - elige una categoria ==='
    for ($i = 0; $i -lt $Cats.Count; $i++) { Write-Host ('  {0,2}) {1}' -f ($i + 1), $Cats[$i].Title) }
    $n = Read-Host "Numero (1-$($Cats.Count))"
    $idx = 0
    if (-not [int]::TryParse($n, [ref]$idx) -or $idx -lt 1 -or $idx -gt $Cats.Count) { Write-Host 'Opcion invalida.'; exit 1 }
    return $Cats[$idx - 1].Key
}

function Select-Language {
    param([string]$Cat)
    $opts = @(Get-CategoryLanguages -Cat $Cat)
    if ($opts.Count -eq 0) { Write-Host "No hay ejemplos con servidor para $Cat."; exit 1 }
    if ($opts.Count -eq 1) { return $opts[0] }
    Write-Host ''
    Write-Host 'Lenguajes disponibles para esta categoria:'
    for ($i = 0; $i -lt $opts.Count; $i++) { Write-Host ('  {0}) {1}' -f ($i + 1), $opts[$i]) }
    $n = Read-Host "Elige un lenguaje (1-$($opts.Count))"
    $idx = 0
    if (-not [int]::TryParse($n, [ref]$idx) -or $idx -lt 1 -or $idx -gt $opts.Count) { Write-Host 'Opcion invalida.'; exit 1 }
    return $opts[$idx - 1]
}

$cat = ''
if ($Category -ne '') {
    foreach ($c in $Cats) { if ($c.Key.StartsWith($Category.ToLower())) { $cat = $c.Key; break } }
    if ($cat -eq '') { Write-Host "No se encontro la categoria '$Category'. Prueba .\demo.cmd sin argumentos."; exit 1 }
} else {
    $cat = Select-Category
}

# ---------- A03: no es servidor, se demuestra con npm audit ----------
if ($cat -eq 'a03-supply-chain') {
    if (-not (Test-Command 'npm')) { Write-Host 'ERROR: falta Node.js / npm. Instalalo con:  winget install OpenJS.NodeJS.LTS'; exit 1 }
    foreach ($variant in @('node-vulnerable', 'node-fixed')) {
        $dir = Join-Path (Join-Path (Join-Path $ExamplesDir $cat) 'config') $variant
        Write-Host ''
        Write-Host ">>> npm audit en $variant :"
        Push-Location $dir
        try {
            & cmd.exe /c 'npm install --no-audit --no-fund >NUL 2>&1'
            & cmd.exe /c 'npm audit'
        } finally {
            Pop-Location
        }
    }
    Write-Host ''
    Write-Host 'Vulnerable: npm audit lista vulnerabilidades conocidas. Fixed: sin hallazgos.'
    Write-Host "El pipeline que detiene la construccion esta en examples\$cat\pipeline\Jenkinsfile"
    exit 0
}

$lang = $Language.ToLower()
if ($lang -eq '') { $lang = Select-Language -Cat $cat }

$vulnDir = Join-Path (Join-Path (Join-Path $ExamplesDir $cat) $lang) 'vulnerable'
$fixedDir = Join-Path (Join-Path (Join-Path $ExamplesDir $cat) $lang) 'fixed'
if (-not ((Test-Path $vulnDir) -and (Test-Path $fixedDir))) {
    Write-Host "No existe examples\$cat\$lang\vulnerable o \fixed."
    Write-Host "Lenguajes disponibles para ${cat}: $((Get-CategoryLanguages -Cat $cat) -join ', ')"
    exit 1
}

# ---------- requisitos ----------
$script:Python = $null
switch ($lang) {
    'java' { if (-not (Assert-Java17)) { exit 1 } }
    'node' {
        if (-not (Test-Command 'node')) { Write-Host 'ERROR: falta Node.js. Instalalo con:  winget install OpenJS.NodeJS.LTS'; exit 1 }
    }
    'python' {
        $script:Python = Get-PythonCommand
        if ($null -eq $script:Python) { Write-Host 'ERROR: falta Python 3. Instalalo con:  winget install Python.Python.3.12'; exit 1 }
    }
    'flutter' {
        if (-not (Test-Command 'dart')) { Write-Host 'ERROR: falta Dart SDK 3.x (o Flutter, que lo incluye). Ver https://docs.flutter.dev/get-started/install/windows'; exit 1 }
    }
}

# ---------- Flutter: no es servidor, corre tests ----------
if ($lang -eq 'flutter') {
    Write-Host ''
    Write-Host "== $cat ($lang) - paquete Dart, se demuestra con tests =="
    foreach ($pair in @(@('VULNERABLE (el ataque tiene exito)', $vulnDir), @('CORREGIDO (el ataque se bloquea)', $fixedDir))) {
        Write-Host ''
        Write-Host ">>> $($pair[0]):"
        Push-Location $pair[1]
        try {
            & cmd.exe /c 'dart pub get >NUL 2>&1'
            & cmd.exe /c 'dart test'
        } finally {
            Pop-Location
        }
    }
    exit 0
}

# ---------- puerto de cada variante (el mismo que usa attack.sh) ----------
function Get-DefaultPort {
    param([string]$Dir, [int]$Fallback)
    $attack = Join-Path $Dir 'attack.sh'
    if (Test-Path $attack) {
        $m = Select-String -Path $attack -Pattern 'PORT:-(\d+)' | Select-Object -First 1
        if ($m) { return [int]$m.Matches[0].Groups[1].Value }
    }
    return $Fallback
}

$dvPort = Get-DefaultPort -Dir $vulnDir -Fallback 8000
$dfPort = Get-DefaultPort -Dir $fixedDir -Fallback 8001
$vPort = Get-FreePort -Preferred $dvPort
$fPort = Get-FreePort -Preferred $dfPort -Avoid $vPort
if ($vPort -ne $dvPort) { Write-Host "AVISO: el puerto $dvPort esta ocupado por otro programa; VULNERABLE usara el $vPort." }
if ($fPort -ne $dfPort) { Write-Host "AVISO: el puerto $dfPort esta ocupado por otro programa; CORREGIDO usara el $fPort." }
$script:Ports = @($vPort, $fPort)

$vLog = Join-Path $env:TEMP 'owasp-demo-vuln.log'
$fLog = Join-Path $env:TEMP 'owasp-demo-fixed.log'
$timeout = 120
if ($lang -eq 'java') { $timeout = 420 }   # la primera vez descarga Maven y las dependencias

try {
    Write-Host ''
    Write-Host "== $cat ($lang) =="
    if ($lang -eq 'java') { Write-Host '(Java compila en el primer arranque; la primera vez puede tardar varios minutos)' }
    Write-Host "Arrancando VULNERABLE (puerto $vPort) y CORREGIDO (puerto $fPort)..."
    $vProc = Start-Server -Dir $vulnDir -Lang $lang -Port $vPort -Log $vLog
    $fProc = Start-Server -Dir $fixedDir -Lang $lang -Port $fPort -Log $fLog

    Write-Host 'Esperando a que respondan...'
    $rv = Wait-Up -Port $vPort -Proc $vProc -TimeoutSeconds $timeout
    $rf = Wait-Up -Port $fPort -Proc $fProc -TimeoutSeconds $timeout
    if ($rv -ne 0 -or $rf -ne 0) {
        Write-Host ''
        Write-Host 'ERROR: alguno de los servidores no arranco. Ultimas lineas del log:'
        Show-LogTail -Title 'VULNERABLE' -Log $vLog
        Show-LogTail -Title 'CORREGIDO' -Log $fLog
        exit 1
    }

    Write-Host ''
    Write-Host '============================================================'
    Write-Host ' Ambos servidores RESPONDIENDO:'
    Write-Host "   VULNERABLE -> http://127.0.0.1:$vPort      (examples\$cat\$lang\vulnerable)"
    Write-Host "   CORREGIDO  -> http://127.0.0.1:$fPort      (examples\$cat\$lang\fixed)"
    Write-Host '============================================================'
    Write-Host ''
    # A09 trata de lo que el servidor REGISTRA, no de lo que responde: tras cada ataque se
    # muestra lo que ese servidor escribio en su log (stdout) mientras lo atacaban.
    function Get-LogLineCount([string]$Log) {
        if (Test-Path $Log) { return @(Get-Content -Path $Log).Count }
        return 0
    }
    function Show-ServerLog([string]$Log, [int]$Before) {
        if ($cat -ne 'a09-logging') { return }
        Start-Sleep -Seconds 1  # dar tiempo a que el servidor vuelque su salida
        $new = @()
        if (Test-Path $Log) { $new = @(Get-Content -Path $Log | Select-Object -Skip $Before) }
        Write-Host ''
        Write-Host "    --- Lo que registro el servidor durante el ataque ($Log) ---"
        if ($new.Count -eq 0) {
            Write-Host '    (nada: ni un evento. El ataque no dejo rastro y nadie fue alertado)'
        } else {
            foreach ($line in $new) { Write-Host "    $line" }
        }
    }

    Write-Host '>>> ATAQUE contra la version VULNERABLE:'
    $n0 = Get-LogLineCount $vLog
    Invoke-Attack -Cat $cat -Port $vPort -Fixed $false
    Show-ServerLog $vLog $n0
    Write-Host ''
    Write-Host '>>> MISMO ATAQUE contra la version CORREGIDA:'
    $n0 = Get-LogLineCount $fLog
    Invoke-Attack -Cat $cat -Port $fPort -Fixed $true
    Show-ServerLog $fLog $n0
    Write-Host ''
    Write-Host '------------------------------------------------------------'
    Write-Host 'Abre las dos URL en el navegador para ver la pagina de cada version.'
    Write-Host "Logs de los servidores:  $vLog   y   $fLog   (los errores, en el mismo nombre + .err)"
    Write-Host "Detalle del caso: examples\$cat\README.md"
    Write-Host '------------------------------------------------------------'
    Write-Host ''
    Write-Host '>> Servidores corriendo. Presiona Ctrl-C para detenerlos. <<'
    if ($cat -eq 'a09-logging') {
        # A09: se muestra EN VIVO lo que registra cada servidor, para probar desde el navegador.
        Write-Host ''
        Write-Host 'Log de los servidores en vivo. Haz intentos de login desde el navegador:'
        Write-Host '   en VULNERABLE no aparecera nada; en CORREGIDO, un evento por intento y la ALERTA.'
        Write-Host ''
        $seenV = Get-LogLineCount $vLog
        $seenF = Get-LogLineCount $fLog
        while ($true) {
            Start-Sleep -Seconds 1
            if (Test-Path $vLog) {
                $lines = @(Get-Content -Path $vLog)
                for ($i = $seenV; $i -lt $lines.Count; $i++) { Write-Host "[servidor VULNERABLE :$vPort] $($lines[$i])" }
                $seenV = $lines.Count
            }
            if (Test-Path $fLog) {
                $lines = @(Get-Content -Path $fLog)
                for ($i = $seenF; $i -lt $lines.Count; $i++) { Write-Host "[servidor CORREGIDO :$fPort] $($lines[$i])" }
                $seenF = $lines.Count
            }
        }
    }
    while ($true) { Start-Sleep -Seconds 1 }
} finally {
    Write-Host ''
    Write-Host 'Deteniendo servidores...'
    Stop-Servers
}
