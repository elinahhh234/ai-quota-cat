# AI 额度小件。读数由同目录 ai_quota.py --feed 提供。
# 平时是小条：每家一个双环，外圈 = 5 小时额度，内圈 = 周额度，中间数字 = 两者里用得多的那个。
# 浅蓝色 = 这个周期的时间走到哪了；用量盖过它时，用一道浅色缺口标出时间，说明用得比时间快。
# 点小条展开成卡片，点「—」收回；拖动可移动，拖右下角缩放；右键可以刷新、换小猫、选显示哪几家、设开机自启或关闭。
# Claude、Codex 每 5 分钟自动查；Antigravity 只在点 ↻ 时查。超过半小时的旧读数会变淡。
# 小猫图片：同目录所有 cat*.png 点一下小猫换一张，记住上次选的；想加图就放一张 cat5.png 这样的透明背景图。
# 由「AI quota」快捷方式启动：conhost.exe --headless 让 PowerShell 不弹黑窗口。
# -Demo 文件：用假数据画一遍，在该文件旁边给每张小猫各存一张 pill 和 card 图后退出，检查外观用。
param([string]$Demo)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
if (-not $Demo) {
    $first = $false
    $mutex = New-Object Threading.Mutex($true, 'Local\AiQuotaCat', [ref]$first)
    if (-not $first) {
        if ((New-Object -ComObject WScript.Shell).AppActivate('AI 额度')) { exit }
        # 窗口已关但后台还在收尾：等它退完再开
        try { if (-not $mutex.WaitOne(10000)) { exit } } catch [Threading.AbandonedMutexException] {}
    }
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI 额度" SizeToContent="WidthAndHeight" WindowStyle="None" ResizeMode="CanMinimize" Topmost="True"
        AllowsTransparency="True" Background="Transparent" FontFamily="Microsoft YaHei UI" FontSize="13" Foreground="#6B4F4F">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#A88585"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Background" Value="#01FFFFFF"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" Padding="7,1"><ContentPresenter/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#FFE9E3"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="Root" HorizontalAlignment="Left" VerticalAlignment="Top">
    <Border x:Name="Pill" Background="#FFFAF4" BorderBrush="#F5D5CF" BorderThickness="2" CornerRadius="34" Padding="10,5,22,5" Cursor="Hand">
      <Grid><StackPanel Orientation="Horizontal">
        <Image x:Name="PicS" ToolTip="点我换一只" Cursor="Hand" Width="44" Height="46" Margin="0,0,4,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
        <StackPanel x:Name="Rings" Orientation="Horizontal"/>
      </StackPanel>
      <Thumb x:Name="GripS" Width="22" Height="22" Margin="0,0,-17,-1" HorizontalAlignment="Right" VerticalAlignment="Bottom" Cursor="SizeNWSE" ToolTip="拖我缩放">
        <Thumb.Template><ControlTemplate TargetType="Thumb"><Grid Background="#01FFFFFF">
          <Path Data="M5,17 Q13,14 16,6 M11,18 Q15,16 17,12" Stroke="#D9A79F" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
        </Grid></ControlTemplate></Thumb.Template>
      </Thumb></Grid>
    </Border>
    <Grid x:Name="Card" Width="400" Visibility="Collapsed">
      <Border x:Name="CardBox" Margin="0,64,0,0" Background="#FFFAF4" BorderBrush="#F5D5CF" BorderThickness="2" CornerRadius="24" Padding="16,8,16,12">
        <StackPanel>
          <DockPanel>
            <Button x:Name="BtnClose" DockPanel.Dock="Right" Content="✕" ToolTip="关闭"/>
            <Button x:Name="BtnMin" DockPanel.Dock="Right" Content="—" ToolTip="收成小条"/>
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="AI 额度（已用）" Foreground="#A88585" Margin="0,0,6,0" VerticalAlignment="Center"/>
              <Button x:Name="BtnRefresh" Content="↻" ToolTip="刷新一次（1 分钟内查过的不重复查）"/>
            </StackPanel>
          </DockPanel>
          <TextBlock x:Name="Say" Text="正在读取喵…" FontWeight="Bold" FontSize="14" TextAlignment="Center" TextWrapping="Wrap" Margin="0,6,0,6"/>
          <Grid x:Name="Table"/>
          <TextBlock x:Name="Updated" FontSize="11" Foreground="#A88585" Margin="2,8,20,0" TextWrapping="Wrap"/>
        </StackPanel>
      </Border>
      <Image x:Name="Pic" ToolTip="点我换一只" Cursor="Hand" Height="78" HorizontalAlignment="Center" VerticalAlignment="Top" RenderOptions.BitmapScalingMode="HighQuality"/>
      <Thumb x:Name="Grip" Width="26" Height="26" HorizontalAlignment="Right" VerticalAlignment="Bottom" Cursor="SizeNWSE" ToolTip="拖我缩放">
        <Thumb.Template><ControlTemplate TargetType="Thumb"><Grid Background="#01FFFFFF">
          <Path Data="M7,17 Q15,15 17,7 M12,18 Q16,17 18,12" Stroke="#D9A79F" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
        </Grid></ControlTemplate></Thumb.Template>
      </Thumb>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
# 任务栏用自己的图标，不和 PowerShell 归在一起
try {
    Add-Type -Namespace Win -Name Shell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][Win.Shell]::SetCurrentProcessExplicitAppUserModelID('AiQuotaCat')
    $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $PSScriptRoot 'cat.ico')), 'None', 'OnLoad')
} catch {}
$ui = @{}
foreach ($n in 'Root','Pill','PicS','Rings','Card','CardBox','BtnClose','BtnMin','BtnRefresh','Say','Table','Updated','Pic','Grip','GripS') { $ui[$n] = $win.FindName($n) }
$Cats = @(foreach ($f in Get-ChildItem -Path $PSScriptRoot -Filter 'cat*.png' | Sort-Object Name) {
    try {
        $bmp = New-Object Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.CacheOption = 'OnLoad'; $bmp.UriSource = New-Object Uri $f.FullName; $bmp.EndInit()
        $bmp
    } catch {}   # 坏图跳过
})
$script:cat = -1
function Step-Cat {
    if (-not $Cats.Count) { return }
    $script:cat = ($script:cat + 1) % $Cats.Count
    $ui.Pic.Source = $ui.PicS.Source = $Cats[$script:cat]
}
if ($Cats.Count) { Step-Cat } else { $ui.PicS.Visibility = 'Collapsed'; $ui.CardBox.Margin = '0' }   # 没有图也能用

# ---- 画数据 ----
function Get-Now { [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
function Test-Passed($w) { $w -and $w.reset -and $w.reset -le (Get-Now) }   # 过了重置时间，旧数字不能再信
function Get-Elapsed($w, $span) {   # 这个周期过了多少（0 到 1）；还没开始计时或已过重置点就没有
    if ($w -and $w.reset -and -not (Test-Passed $w)) { [Math]::Max([double]0, [Math]::Min([double]1, 1 - ($w.reset - (Get-Now)) / $span)) }
}
$H5 = 5 * 3600; $Week = 7 * 86400
function Get-Color($p) { if ($p -ge 90) { '#E88C8C' } elseif ($p -ge 70) { '#F8DE9B' } else { '#8DBBE6' } }
function Format-Clock($sec) {
    $t = [DateTimeOffset]::FromUnixTimeSeconds([long]$sec).LocalDateTime
    if ($t.Date -eq (Get-Date).Date) { $t.ToString('HH:mm') } else { $t.ToString('M月d日 HH:mm') }
}
function Format-Left($sec) {
    $s = [Math]::Max(0, $sec - (Get-Now))
    if ($s -ge 86400) { '{0} 天 {1} 小时' -f [Math]::Floor($s / 86400), [Math]::Floor($s % 86400 / 3600) }
    elseif ($s -ge 3600) { '{0} 小时 {1} 分' -f [Math]::Floor($s / 3600), [Math]::Floor($s % 3600 / 60) }
    else { '{0} 分钟' -f [Math]::Ceiling($s / 60) }
}
function New-Text($text, $color = '#6B4F4F', $size = 13) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $text; $t.Foreground = $color; $t.FontSize = $size; $t.VerticalAlignment = 'Center'
    $t
}
function Add-At($e, $row, $col) {
    [Windows.Controls.Grid]::SetRow($e, $row); [Windows.Controls.Grid]::SetColumn($e, $col)
    [void]$ui.Table.Children.Add($e)
}
foreach ($w in 104, 130, 130) {
    $c = New-Object Windows.Controls.ColumnDefinition; $c.Width = $w; $ui.Table.ColumnDefinitions.Add($c)
}
function New-Bar($w, $span) {   # 进度条 + 下面一行「多久后重置」
    $bw = 120
    $p = New-Object Windows.Controls.StackPanel; $p.HorizontalAlignment = 'Right'; $p.VerticalAlignment = 'Center'
    $g = New-Object Windows.Controls.Grid
    $g.Width = $bw; $g.Height = 18
    $g.Clip = New-Object Windows.Media.RectangleGeometry((New-Object Windows.Rect(0, 0, $bw, 18)), 9, 9)
    $old = Test-Passed $w
    $use = $(if ($w -and -not $old) { [Math]::Max([double]0, [Math]::Min([double]100, [double]$w.used)) } else { [double]0 })
    foreach ($q in @([double]100, '#F4EEEA'), @([double](100 * (Get-Elapsed $w $span)), '#CFE1F3'), @($use, (Get-Color $use))) {
        $b = New-Object Windows.Shapes.Rectangle
        $b.Fill = $q[1]; $b.Width = $bw * $q[0] / 100; $b.HorizontalAlignment = 'Left'
        [void]$g.Children.Add($b)
    }
    $gone = Get-Elapsed $w $span
    if ($null -ne $gone -and $use -gt 100 * $gone) {
        $b = New-Object Windows.Shapes.Rectangle
        $b.Fill = '#FFFAF4'; $b.Width = 2.5; $b.HorizontalAlignment = 'Left'; $b.Margin = New-Object Windows.Thickness (($bw - 2.5) * $gone), 0, 0, 0
        [void]$g.Children.Add($b)
    }
    $t = New-Text $(if (-not $w) { '没有数据' } elseif ($old) { '已重置，待刷新' } else { '{0:N0}%' -f $w.used }) '#6B4F4F' 11
    $t.HorizontalAlignment = 'Center'
    if ($gone -gt 0.36 -and $gone -lt 0.64) { $t.HorizontalAlignment = 'Left'; $t.Margin = '9,0,0,0' }   # 时间标记在中间时数字让到左边
    [void]$g.Children.Add($t)
    [void]$p.Children.Add($g)
    $s = New-Text $(if (-not $w -or $old) { ' ' } elseif ($w.reset) { (Format-Left $w.reset) + '后重置' } else { '还没开始计时' }) '#A88585' 10
    $s.HorizontalAlignment = 'Center'; [void]$p.Children.Add($s)
    if ($w -and $w.reset) { $p.ToolTip = '重置时间 ' + (Format-Clock $w.reset) + $(if ($null -ne $gone) { "`n时间过了 {0:N0}%，额度用了 {1:N0}%" -f (100 * $gone), $w.used }) }
    $p
}
function New-Arc($size, $thick, $used, $gone) {   # 用虚线长度画弧，从 12 点方向开始
    $g = New-Object Windows.Controls.Grid; $g.Width = $size; $g.Height = $size
    foreach ($q in @([double]100, '#F4EEEA'), @([double](100 * $gone), '#CFE1F3'), @([double]$used, (Get-Color $used))) {
        if ($q[0] -le 0) { continue }
        $e = New-Object Windows.Shapes.Ellipse
        $e.Width = $size; $e.Height = $size; $e.StrokeThickness = $thick; $e.Stroke = $q[1]
        $e.HorizontalAlignment = 'Center'; $e.VerticalAlignment = 'Center'
        if ($q[0] -lt 100) {
            $len = [Math]::PI * ($size - $thick) / $thick
            $e.StrokeDashArray = New-Object Windows.Media.DoubleCollection (, [double[]]@(($len * $q[0] / 100), ($len * 2)))
            $e.RenderTransformOrigin = '0.5,0.5'; $e.RenderTransform = New-Object Windows.Media.RotateTransform -90
        }
        [void]$g.Children.Add($e)
    }
    if ($null -ne $gone -and $used -gt 100 * $gone) {   # 用得比时间快：底轨被盖住了，留一道浅色缺口标出时间：从 12 点方向顺时针转过去
        $e = New-Object Windows.Shapes.Rectangle
        $e.Width = 2; $e.Height = $thick + 1; $e.Fill = '#FFFAF4'; $e.HorizontalAlignment = 'Center'; $e.VerticalAlignment = 'Top'
        $e.Margin = '0,-0.5,0,0'; $e.RenderTransform = New-Object Windows.Media.RotateTransform (360 * $gone), 1, ($size / 2 + 0.5)
        [void]$g.Children.Add($e)
    }
    $g
}
function Get-Worst($rows, $key) {   # 同一家有几组时取用得最多的
    $rows | ForEach-Object { $_.$key } | Where-Object { $_ -and -not (Test-Passed $_) } | Sort-Object { [double]$_.used }, { [bool]$_.reset } -Descending | Select-Object -First 1
}
$Names = [ordered]@{ claude = 'Claude'; codex = 'Codex'; antigravity = 'Antigravity' }
$script:hide = @()   # 不显示、也不查的
function Get-Shown { $Names.Keys | Where-Object { $_ -notin $script:hide } }
function Show-Data($d) {
    $script:last = $d
    $ui.Rings.Children.Clear(); $ui.Table.Children.Clear(); $ui.Table.RowDefinitions.Clear()
    $n = 1; foreach ($k in Get-Shown) { $n += [Math]::Max(1, @($d.$k.rows).Count) }
    foreach ($i in 1..$n) {
        $r = New-Object Windows.Controls.RowDefinition; $r.Height = $(if ($i -eq 1) { 22 } else { 40 }); $ui.Table.RowDefinitions.Add($r)
    }
    foreach ($h in @('5 小时', 1), @('本周', 2)) { $t = New-Text $h[0] '#A88585' 11; $t.HorizontalAlignment = 'Center'; $t.Margin = '10,0,0,0'; Add-At $t 0 $h[1] }
    $row = 1; $high = @(); $bad = @(); $busy = @(); $times = @()
    foreach ($k in Get-Shown) {
        $s = $d.$k; $name = $Names[$k]; $rows = @($s.rows)
        if ($s.err) { $bad += $name }
        if ($s.busy) { $busy += $name }
        $dim = $(if ($s.err -or ($s.at -and (Get-Now) - $s.at -gt 1800)) { 0.5 } else { 1 })
        # 卡片
        if (-not $rows.Count) { $rows = @([pscustomobject]@{ name = $name; h5 = $null; week = $null; note = '' }) }
        foreach ($r in $rows) {
            $p = New-Object Windows.Controls.StackPanel; $p.VerticalAlignment = 'Center'
            $t = New-Text $name $(if ($s.err) { '#D0453F' } else { '#6B4F4F' }); $t.FontWeight = 'Bold'; [void]$p.Children.Add($t)
            if ($r.name -ne $name) { [void]$p.Children.Add((New-Text $r.name '#A88585' 10)) }
            $tip = (([string]$r.note).Trim() + "`n" + $(if ($s.err) { '读取失败：' + $s.err })).Trim()
            if ($tip) { $p.ToolTip = $tip }
            Add-At $p $row 0
            $c = 1; foreach ($w in @($r.h5, $H5), @($r.week, $Week)) { $b = New-Bar $w[0] $w[1]; $b.Opacity = $dim; Add-At $b $row $c; $c++ }
            foreach ($w in @($r.h5, '5 小时'), @($r.week, '本周')) {
                if ($w[0] -and -not (Test-Passed $w[0]) -and $w[0].used -ge 90) { $high += '{0} {1}' -f $(if ($r.name -ne $name) { "$name $($r.name)" } else { $name }), $w[1] }
            }
            $row++
        }
        # 小条
        $wa = Get-Worst $s.rows 'h5'; $wb = Get-Worst $s.rows 'week'
        $a = $wa.used; $b = $wb.used; $ga = Get-Elapsed $wa $H5; $gb = Get-Elapsed $wb $Week
        $top = $(if ($null -ne $a -or $null -ne $b) { [Math]::Max([double]$a, [double]$b) })
        $ring = New-Object Windows.Controls.Grid; $ring.Width = 42; $ring.Height = 42
        [void]$ring.Children.Add((New-Arc 42 4.5 ([double]$a) $ga)); [void]$ring.Children.Add((New-Arc 30 3.5 ([double]$b) $gb))
        $t = New-Text $(if ($null -eq $top) { '?' } else { '{0:N0}' -f $top }) '#6B4F4F' 10; $t.FontWeight = 'Bold'; $t.HorizontalAlignment = 'Center'
        [void]$ring.Children.Add($t)
        $p = New-Object Windows.Controls.StackPanel; $p.Margin = '5,0,5,0'; $p.Background = '#01FFFFFF'
        $p.Opacity = $dim
        [void]$p.Children.Add($ring)
        $t = New-Text $name $(if ($s.err) { '#D0453F' } else { '#977474' }) 9; $t.HorizontalAlignment = 'Center'; [void]$p.Children.Add($t)
        $show = { param($v, $g) if ($null -eq $v) { '待刷新' } else { ('已用 {0:N0}%' -f $v) + $(if ($null -ne $g) { '，时间过了 {0:N0}%' -f (100 * $g) }) } }
        $p.ToolTip = "{0}`n外圈 5 小时：{1}`n内圈 本周：{2}{3}" -f $name, (& $show $a $ga), (& $show $b $gb), $(if ($s.at) { "`n查于 " + (Format-Clock $s.at) })
        [void]$ui.Rings.Children.Add($p)
        $times += $name + ' ' + $(if ($s.at) { Format-Clock $s.at } else { '还没查过' })
    }
    $ui.Say.Text = $(if ($high) { ($high -join '、') + ' 快用完了喵！' } elseif ($bad) { ($bad -join '、') + ' 没读到喵，鼠标放名字上看原因' }
        elseif ($busy) { '正在读取喵…' } else { '额度还够用喵' })
    $ui.Updated.Text = '更新于  ' + ($times -join '  ·  ') + "`n" + $(if ('antigravity' -notin $script:hide) { 'Antigravity 不自动查，点 ↻ 才更新；' }) + '浅蓝是时间走到哪了'
}

# ---- 窗口 ----
$script:zoom = 1.0; $script:open = $false; $script:dx = 0; $script:dy = 0
function Set-Zoom($z) { $script:zoom = [Math]::Max(0.6, [Math]::Min(2.5, $z)); $ui.Root.LayoutTransform = New-Object Windows.Media.ScaleTransform $script:zoom, $script:zoom }
function Get-WorkArea {
    $src = [Windows.PresentationSource]::FromVisual($win)
    $a = [Windows.Forms.Screen]::FromHandle((New-Object Windows.Interop.WindowInteropHelper $win).Handle).WorkingArea
    $k = $src.CompositionTarget.TransformFromDevice.M11
    New-Object Windows.Rect ($a.X * $k), ($a.Y * $k), ($a.Width * $k), ($a.Height * $k)
}
function Set-Open($on) {   # 展开时超出屏幕就挪进来，收起时挪回原处
    $script:open = $on
    $ui.Pill.Visibility = $(if ($on) { 'Collapsed' } else { 'Visible' })
    $ui.Card.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' })
    $win.UpdateLayout()
    if (-not $on) { $win.Left -= $script:dx; $win.Top -= $script:dy; $script:dx = $script:dy = 0 }
    $x = $win.Left; $y = $win.Top; $a = Get-WorkArea
    $win.Left = [Math]::Max($a.Left, [Math]::Min($x, $a.Right - $win.ActualWidth))
    $win.Top = [Math]::Max($a.Top, [Math]::Min($y, $a.Bottom - $win.ActualHeight))
    if ($on) { $script:dx = $win.Left - $x; $script:dy = $win.Top - $y }
}
Set-Zoom 1

if ($Demo) {
    Show-Data ([IO.File]::ReadAllText($Demo) | ConvertFrom-Json)
    $win.Left = -5000; $win.Top = 0; $win.Show()
    foreach ($c in $Cats) { foreach ($v in 'Pill', 'Card') {
        $ui.Pill.Visibility = $ui.Card.Visibility = 'Collapsed'; $ui[$v].Visibility = 'Visible'; $win.UpdateLayout()
        $img = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int](2 * $ui.Root.ActualWidth)), ([int](2 * $ui.Root.ActualHeight)), 192, 192, ([Windows.Media.PixelFormats]::Pbgra32)
        $img.Render($ui.Root)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($img))
        $fs = [IO.File]::Create((Join-Path (Split-Path $Demo) "$($v.ToLower())$($script:cat).png")); $enc.Save($fs); $fs.Close()
    }; Step-Cat }
    $win.Close(); exit
}

# 被别的置顶大窗口（例如最大化的 Claude）盖住时重新提到最前；和服务器小猫同一套办法
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class ZTop {
  [StructLayout(LayoutKind.Sequential)] struct R { public int l, t, r, b; }
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint c);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int s);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
  public static void Lift(IntPtr me) {
    R m; GetWindowRect(me, out m);
    for (IntPtr h = GetWindow(me, 3); h != IntPtr.Zero; h = GetWindow(h, 3)) {
      R r; int c = 0;
      if (!IsWindowVisible(h) || !GetWindowRect(h, out r) || r.r - r.l < 600 || r.b - r.t < 400) continue;
      DwmGetWindowAttribute(h, 14, out c, 4);
      if (c == 0 && r.l < m.r && r.r > m.l && r.t < m.b && r.b > m.t) { SetWindowPos(me, new IntPtr(-1), 0, 0, 0, 0, 0x13); return; }
    }
  }
}
'@

$PosFile = Join-Path $PSScriptRoot 'ai_quota_window.json'
$wa = [Windows.SystemParameters]::WorkArea
$win.Left = $wa.Right - 260; $win.Top = $wa.Top + 60; $wantOpen = $false
try {
    $z = Get-Content -LiteralPath $PosFile -Raw -ErrorAction Stop | ConvertFrom-Json
    Set-Zoom $z.zoom; $wantOpen = [bool]$z.open
    $script:hide = @($z.hide | Where-Object { $_ -in $Names.Keys })
    if ($null -ne $z.cat) { $script:cat = [int]$z.cat - 1; Step-Cat }
    $sp = [Windows.SystemParameters]
    if ($z.x -ge $sp::VirtualScreenLeft -and $z.x -lt $sp::VirtualScreenLeft + $sp::VirtualScreenWidth - 80 -and
        $z.y -ge $sp::VirtualScreenTop -and $z.y -lt $sp::VirtualScreenTop + $sp::VirtualScreenHeight - 60) { $win.Left = $z.x; $win.Top = $z.y }
} catch {}

function Send-Line($t) { try { $feed.StandardInput.WriteLine($t); $feed.StandardInput.Flush() } catch {} }
function Send-Refresh { Send-Line 'refresh' }
$win.Add_MouseLeftButtonDown({
    $x = $win.Left; $y = $win.Top; $onCat = $_.OriginalSource -is [Windows.Controls.Image]
    try { $win.DragMove() } catch {}   # 松开鼠标才返回；没移动就是点击
    if ([Math]::Abs($win.Left - $x) + [Math]::Abs($win.Top - $y) -ge 4) { return }
    if ($onCat) { Step-Cat } elseif (-not $script:open) { Set-Open $true }
})
foreach ($g in $ui.Grip, $ui.GripS) { $g.Add_DragDelta({ Set-Zoom ($script:zoom * (1 + $_.HorizontalChange / $ui.Root.ActualWidth)) }) }
$ui.BtnMin.Add_Click({ Set-Open $false })
$ui.BtnClose.Add_Click({ $win.Close() })
$ui.BtnRefresh.Add_Click({ Send-Refresh })
$menu = New-Object Windows.Controls.ContextMenu
foreach ($m in @('刷新一次', { Send-Refresh }), @('换一只小猫', { Step-Cat }), @('关闭', { $win.Close() })) {
    $i = New-Object Windows.Controls.MenuItem; $i.Header = $m[0]; $i.Add_Click($m[1]); [void]$menu.Items.Add($i)
}
$AutoLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'AI quota.lnk'
$auto = New-Object Windows.Controls.MenuItem; $auto.Header = '开机自启'; $auto.IsCheckable = $true; $auto.IsChecked = Test-Path -LiteralPath $AutoLnk
$auto.Add_Click({
    try {
        if ($auto.IsChecked) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'AI quota.lnk') -Destination $AutoLnk } else { Remove-Item -LiteralPath $AutoLnk }
    } catch { $auto.IsChecked = Test-Path -LiteralPath $AutoLnk }
})
$menu.Items.Insert(1, $auto)
$script:boxes = @()
foreach ($k in $Names.Keys) {
    $i = New-Object Windows.Controls.MenuItem; $i.Header = '显示 ' + $Names[$k]; $i.IsCheckable = $true; $i.IsChecked = $k -notin $script:hide; $i.Tag = $k
    $i.Add_Click({
        if (-not $this.IsChecked -and @(Get-Shown).Count -le 1) { $this.IsChecked = $true; return }   # 至少留一家
        $k = $this.Tag; $script:hide = @($script:hide | Where-Object { $_ -ne $k }) + @(if (-not $this.IsChecked) { $k })
        Send-Line $(if ($this.IsChecked) { "show $k" } else { "hide $k" })
        if ($script:last) { Show-Data $script:last }
    })
    $script:boxes += $i; $menu.Items.Insert(1 + $script:boxes.Count, $i)
}
$ui.Root.ContextMenu = $menu
$win.Add_ContentRendered({ Set-Open $wantOpen })

$si = New-Object Diagnostics.ProcessStartInfo 'python', "`"$(Join-Path $PSScriptRoot 'ai_quota.py')`" --feed $($script:hide -join ' ')"
$si.UseShellExecute = $false; $si.CreateNoWindow = $true
$si.RedirectStandardInput = $true; $si.RedirectStandardOutput = $true
$feed = [Diagnostics.Process]::Start($si)
$script:line = $feed.StandardOutput.ReadLineAsync()
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    if (-not $script:line.IsCompleted) { return }
    $text = $script:line.Result
    if ($null -eq $text) { $timer.Stop(); $slow.Stop(); $ui.Say.Text = '读数程序停了，请重新打开喵'; $ui.Rings.Opacity = 0.4; return }
    Show-Data (ConvertFrom-Json $text)
    $script:line = $feed.StandardOutput.ReadLineAsync()
})
$slow = New-Object Windows.Threading.DispatcherTimer   # 倒计时和「已重置」要跟着时间走
$slow.Interval = [TimeSpan]::FromSeconds(30)
$slow.Add_Tick({ if ($script:last) { Show-Data $script:last } })
$lift = New-Object Windows.Threading.DispatcherTimer
$lift.Interval = [TimeSpan]::FromSeconds(1)
$lift.Add_Tick({ if ($win.WindowState -ne 'Minimized') { [ZTop]::Lift((New-Object Windows.Interop.WindowInteropHelper $win).Handle) } })
$win.Add_Closing({
    try { $b = $win.RestoreBounds; @{ x = $b.Left - $script:dx; y = $b.Top - $script:dy; zoom = $script:zoom; open = $script:open; cat = $script:cat; hide = @($script:hide) } | ConvertTo-Json | Set-Content -LiteralPath $PosFile -Encoding utf8 } catch {}
})
$timer.Start(); $slow.Start(); $lift.Start()
try { [void]$win.ShowDialog() }
finally {
    $timer.Stop()
    try { $feed.StandardInput.Close(); [void]$feed.WaitForExit(5000) } catch {}
}
