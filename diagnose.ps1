# Диагностика: почему точка не видна поверх игры.
# Запускать при ЗАПУЩЕННОЙ CS2 и запущенном cs2-dot.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -Namespace Dg -Name N -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
[DllImport("user32.dll")] public static extern IntPtr GetTopWindow(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
public struct RECT { public int L, T, R, B; }
public delegate bool EnumProc(IntPtr h, IntPtr l);
'@

[void][Dg.N]::SetProcessDPIAware()

$out = New-Object System.Collections.Generic.List[string]
function Say($t) { $script:out.Add($t); Write-Host $t }

function WinInfo($h) {
    $sb = New-Object System.Text.StringBuilder 512
    [void][Dg.N]::GetWindowTextW($h, $sb, 512)
    $title = $sb.ToString()
    $cb = New-Object System.Text.StringBuilder 512
    [void][Dg.N]::GetClassNameW($h, $cb, 512)
    $r = New-Object Dg.N+RECT
    [void][Dg.N]::GetWindowRect($h, [ref]$r)
    $pid2 = 0; [void][Dg.N]::GetWindowThreadProcessId($h, [ref]$pid2)
    $proc = ''
    try { $proc = (Get-Process -Id $pid2 -ErrorAction Stop).ProcessName } catch { $proc = "pid$pid2" }
    [pscustomobject]@{
        H = $h; Title = $title; Class = $cb.ToString(); Proc = $proc
        Style = [Dg.N]::GetWindowLong($h, -16)
        ExStyle = [Dg.N]::GetWindowLong($h, -20)
        L = $r.L; T = $r.T; R = $r.R; B = $r.B
        Vis = [Dg.N]::IsWindowVisible($h)
    }
}

function MonIndex($x, $y) {
    $all = [System.Windows.Forms.Screen]::AllScreens
    for ($i = 0; $i -lt $all.Length; $i++) {
        $b = $all[$i].Bounds
        if ($x -ge $b.Left -and $x -lt $b.Right -and $y -ge $b.Top -and $y -lt $b.Bottom) { return $i }
    }
    return -1
}

Write-Host ''
Write-Host '  Переключись в CS2 и оставь её на экране. Замер через 10 секунд.' -ForegroundColor Yellow
Write-Host ''
for ($i = 10; $i -gt 0; $i--) { Write-Host -NoNewline "`r  $i...   "; Start-Sleep 1 }
Write-Host "`r          "

$fg = [Dg.N]::GetForegroundWindow()

# --- мониторы ---
Say ''
Say '=== МОНИТОРЫ ==='
$all = [System.Windows.Forms.Screen]::AllScreens
for ($i = 0; $i -lt $all.Length; $i++) {
    $b = $all[$i].Bounds
    Say ("  [{0}] {1}x{2} @ {3},{4}{5}" -f $i, $b.Width, $b.Height, $b.Left, $b.Top, $(if ($all[$i].Primary) { '  (основной)' } else { '' }))
}

# --- собираем окна в порядке z-order (сверху вниз) ---
$z = New-Object System.Collections.Generic.List[object]
$h = [Dg.N]::GetTopWindow([IntPtr]::Zero)
while ($h -ne [IntPtr]::Zero) {
    if ([Dg.N]::IsWindowVisible($h)) { $z.Add((WinInfo $h)) }
    $h = [Dg.N]::GetWindow($h, 2)   # GW_HWNDNEXT
}

$overlay = $z | Where-Object { $_.Title -eq 'cs2-dot overlay' } | Select-Object -First 1
$game = $z | Where-Object { $_.Proc -match '^cs2$' -and ($_.R - $_.L) -gt 200 } | Select-Object -First 1

# --- окно игры ---
Say ''
Say '=== ОКНО CS2 ==='
if (-not $game) {
    Say '  Окно cs2.exe не найдено.'
    Say '  Либо игра не запущена, либо она в ЭКСКЛЮЗИВНОМ полноэкранном режиме,'
    Say '  где окно недоступно для перечисления. В этом режиме оверлеи не работают.'
} else {
    $mi = MonIndex ($game.L + 10) ($game.T + 10)
    $topmost = ($game.ExStyle -band 0x8) -ne 0
    $popup = ($game.Style -band 0x80000000) -ne 0
    $caption = ($game.Style -band 0x00C00000) -eq 0x00C00000
    Say ("  rect      : {0},{1} - {2},{3}  ({4}x{5})" -f $game.L, $game.T, $game.R, $game.B, ($game.R - $game.L), ($game.B - $game.T))
    Say ("  монитор   : {0}" -f $mi)
    Say ("  style     : 0x{0:X8}   рамка/заголовок: {1}" -f $game.Style, $(if ($caption) { 'есть (оконный режим)' } else { 'нет (безрамочный)' }))
    Say ("  exstyle   : 0x{0:X8}   TOPMOST: {1}" -f $game.ExStyle, $(if ($topmost) { 'ДА' } else { 'нет' }))
    Say ("  активное  : {0}" -f $(if ($fg -eq $game.H) { 'да' } else { 'НЕТ — игра не в фокусе, замер может врать' }))
    if ($caption) {
        Say '  режим     : обычный оконный — внешние оверлеи работают'
    } else {
        Say '  режим     : безрамочное окно во весь экран.'
        Say '              По стилю окна эксклюзивный полноэкранный и полноэкранный'
        Say '              оконный НЕ различаются — оба выглядят так. Решает только'
        Say '              проверка пикселя ниже.'
    }
}

# --- наше окно ---
Say ''
Say '=== ОВЕРЛЕЙ cs2-dot ==='
if (-not $overlay) {
    Say '  Окно оверлея не найдено — приложение не запущено или точка скрыта (Ctrl+Alt+H).'
} else {
    $cxp = [int](($overlay.L + $overlay.R) / 2)
    $cyp = [int](($overlay.T + $overlay.B) / 2)
    $omi = MonIndex $cxp $cyp
    Say ("  rect      : {0},{1} - {2},{3}   центр точки: {4},{5}" -f $overlay.L, $overlay.T, $overlay.R, $overlay.B, $cxp, $cyp)
    Say ("  монитор   : {0}" -f $omi)
    Say ("  exstyle   : 0x{0:X8}   TOPMOST: {1}" -f $overlay.ExStyle, $(if (($overlay.ExStyle -band 0x8) -ne 0) { 'ДА' } else { 'НЕТ' }))

    if ($game -and $omi -ne (MonIndex ($game.L + 10) ($game.T + 10))) {
        Say ''
        Say '  >>> ТОЧКА НА ДРУГОМ МОНИТОРЕ, ЧЕМ ИГРА. Смени монитор в настройках cs2-dot.'
    }

    # положение в z-order
    $zi = -1; $gi = -1
    for ($i = 0; $i -lt $z.Count; $i++) {
        if ($z[$i].H -eq $overlay.H) { $zi = $i }
        if ($game -and $z[$i].H -eq $game.H) { $gi = $i }
    }
    Say ''
    Say ("  позиция в z-order: оверлей #{0}, игра #{1}   (0 = самое верхнее)" -f $zi, $gi)
    if ($gi -ge 0 -and $zi -gt $gi) {
        Say '  >>> ИГРА ВЫШЕ ОВЕРЛЕЯ В Z-ORDER — точка перекрыта окном игры.'
    } elseif ($gi -ge 0) {
        Say '  Оверлей выше игры в z-order — по z-order всё правильно.'
    }
    if ($zi -gt 0) {
        Say '  Окна над оверлеем:'
        for ($i = 0; $i -lt $zi; $i++) {
            $w = $z[$i]
            Say ("    #{0} {1,-16} '{2}'  {3},{4}-{5},{6}" -f $i, $w.Proc, $w.Title, $w.L, $w.T, $w.R, $w.B)
        }
    }

    # что реально на экране в этой точке
    Say ''
    Say '=== ПИКСЕЛЬ НА ЭКРАНЕ ==='
    try {
        $bmp = New-Object System.Drawing.Bitmap 1, 1
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($cxp, $cyp, 0, 0, (New-Object System.Drawing.Size 1, 1))
        $g.Dispose()
        $c = $bmp.GetPixel(0, 0)
        Say ("  цвет в точке {0},{1}: R={2} G={3} B={4}" -f $cxp, $cyp, $c.R, $c.G, $c.B)
        if ($c.R -gt 140 -and $c.G -lt 100 -and $c.B -lt 100) {
            Say '  >>> ТОЧКА НАРИСОВАНА. Если глазами её не видно — игра в эксклюзивном'
            Say '      полноэкранном режиме и выводит кадр мимо композитора Windows.'
        } else {
            Say '  >>> В этой точке не красный.'
            Say '      Если z-order и монитор выше указаны верно — игра выводит кадр'
            Say '      мимо композитора Windows, и НИКАКОЕ внешнее окно поверх неё'
            Say '      не появится. Лечится только сменой режима отображения в игре.'
        }
        $bmp.Dispose()
    } catch {
        Say ("  снимок экрана не удался: {0}" -f $_.Exception.Message)
    }
}

Say ''
$dst = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Definition) 'diagnose.txt'
Set-Content -Path $dst -Value $out -Encoding UTF8
Say "Отчёт сохранён: $dst"
Write-Host ''
Write-Host 'Нажми Enter, чтобы закрыть.' -ForegroundColor Yellow
[void](Read-Host)
