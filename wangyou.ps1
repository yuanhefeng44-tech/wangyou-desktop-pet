# 忘忧桌宠 v8 帧动画版（绿幕AI动画抠像，学大肥鱼管线）
# v4 - 参考大肥鱼桌宠的功能思路迭代（Q弹/甩出物理/边缘吸附/待办/天气/番茄钟/好感度/托盘/穿透/配置记忆）
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Speech
Add-Type -AssemblyName Microsoft.VisualBasic
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class WangyouWin32 {
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
}
"@
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$imgPath = Join-Path $scriptDir "wangyou.png"

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="忘忧桌宠" Width="270" Height="380"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize">
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="80"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>
    <Border x:Name="Bubble" Grid.Row="0" Background="#F7FFF8EC" BorderBrush="#E8B36A"
            BorderThickness="1.5" CornerRadius="14" Padding="12,8" Margin="18,6,18,2"
            Visibility="Hidden" VerticalAlignment="Bottom">
      <TextBlock x:Name="BubbleText" Text="" FontSize="14" Foreground="#6B4A1F"
                 TextWrapping="Wrap" TextAlignment="Center" FontFamily="Microsoft YaHei UI"/>
    </Border>
    <Grid Grid.Row="1">
      <Ellipse x:Name="Shadow" Width="130" Height="22" Fill="#33000000"
               HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,6"/>
      <Image x:Name="Pet" Stretch="Uniform" Cursor="Hand" RenderTransformOrigin="0.5,0.55">
        <Image.Effect>
          <DropShadowEffect Color="#B26A1B" BlurRadius="14" ShadowDepth="3" Opacity="0.35"/>
        </Image.Effect>
        <Image.ContextMenu>
          <ContextMenu FontFamily="Microsoft YaHei UI">
            <MenuItem x:Name="MenuTalk" Header="和忘忧说句话"/>
            <MenuItem x:Name="MenuAction" Header="表演一个动作"/>
            <MenuItem x:Name="MenuFeed" Header="喂一颗纸星星"/>
            <MenuItem x:Name="MenuTodoAdd" Header="记一件待办"/>
            <MenuItem x:Name="MenuTodoList" Header="看看待办清单"/>
            <MenuItem x:Name="MenuWeather" Header="查看天气"/>
            <MenuItem x:Name="MenuPomodoro" Header="专注25分钟：开始/取消"/>
            <MenuItem x:Name="MenuVoice" Header="语音播报：开/关"/>
            <MenuItem x:Name="MenuLock" Header="锁定位置：开/关"/>
            <MenuItem x:Name="MenuClickThrough" Header="鼠标穿透：开/关（托盘可恢复）"/>
            <MenuItem x:Name="MenuAutostart" Header="开机自启：开/关"/>
            <MenuItem x:Name="MenuWander" Header="散步：开/关"/>
            <MenuItem x:Name="MenuBigger" Header="变大一点"/>
            <MenuItem x:Name="MenuSmaller" Header="变小一点"/>
            <MenuItem x:Name="MenuOpacity" Header="半透明：开/关"/>
            <MenuItem x:Name="MenuTopmost" Header="置顶：开/关"/>
            <Separator/>
            <MenuItem x:Name="MenuOpenClaude" Header="打开 Muse"/>
            <MenuItem x:Name="MenuExit" Header="让忘忧休息（退出）"/>
          </ContextMenu>
        </Image.ContextMenu>
      </Image>
      <Canvas x:Name="Fx" IsHitTestVisible="False"/>
      <TextBlock x:Name="Zzz" Text="Z z z" FontSize="20" FontWeight="Bold" Foreground="#7A9CC6"
                 HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,18,26,0"
                 Visibility="Hidden" FontFamily="Microsoft YaHei UI"/>
    </Grid>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)
$pet = $window.FindName("Pet")
$bubble = $window.FindName("Bubble")
$bubbleText = $window.FindName("BubbleText")
$shadow = $window.FindName("Shadow")
$fx = $window.FindName("Fx")
$zzz = $window.FindName("Zzz")

$bmp = New-Object Windows.Media.Imaging.BitmapImage
$bmp.BeginInit()
$bmp.UriSource = New-Object Uri($imgPath)
$bmp.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
$bmp.EndInit()
$pet.Source = $bmp
# Q版表情贴纸预载
$script:stateImages = @{}
foreach ($name in @("idle","sleep","surprised","stars","sad","thinking")) {
    $path = Join-Path $scriptDir "states\$name.png"
    if (Test-Path $path) {
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.UriSource = New-Object Uri($path)
        $bi.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bi.EndInit()
        $script:stateImages[$name] = $bi
    }
}
$script:currentState = "idle"
$script:stateUntil = [DateTime]::MinValue
$script:lastInteract = [DateTime]::Now
function Set-State([string]$name, [double]$seconds) {
    if ($script:stateImages.ContainsKey($name)) {
        $pet.Source = $script:stateImages[$name]
        $script:currentState = $name
        if ($seconds -gt 0) { $script:stateUntil = [DateTime]::Now.AddSeconds($seconds) }
        else { $script:stateUntil = [DateTime]::MaxValue }
    }
}

# 变换组：翻转/转身 + 倾斜(伪3D) + 呼吸缩放 + 浮动
$flip = New-Object Windows.Media.ScaleTransform 1, 1
$skew = New-Object Windows.Media.SkewTransform 0, 0
$rotate = New-Object Windows.Media.RotateTransform 0
$move = New-Object Windows.Media.TranslateTransform 0, 0
$group = New-Object Windows.Media.TransformGroup
$group.Children.Add($flip)
$group.Children.Add($skew)
$group.Children.Add($rotate)
$group.Children.Add($move)
$pet.RenderTransform = $group

$work = [Windows.SystemParameters]::WorkArea
$window.Left = $work.Right - $window.Width - 30
$window.Top = $work.Bottom - $window.Height - 10

$script:phrases = @(
    "烦恼交给我，我折成纸星星收好啦 🌼",
    "萱草花开，忘忧随光而来。",
    "累了就歇一会儿，我陪你。",
    "记得喝水哦，纸星星也要补充水分。",
    "眼睛看屏幕好久啦，望望远处吧。",
    "今天也要顺顺利利的，我在罐子里给你留了好运。",
    "有什么心事，说给我听听？",
    "小跟班说它也想你了 ⭐",
    "慢慢来，不着急，我陪着你呢。",
    "伸个懒腰吧，我数三下：一、二、三！"
)
$script:bubbleUntil = [DateTime]::MinValue
function Show-Phrase([string]$text) {
    $bubbleText.Text = $text
    $bubble.Visibility = "Visible"
    $script:bubbleUntil = [DateTime]::Now.AddSeconds(4.5)
    if (Get-Command Speak-Text -ErrorAction SilentlyContinue) { Speak-Text $text }
}
function Show-RandomPhrase { Show-Phrase $script:phrases[(Get-Random -Maximum $script:phrases.Count)] }

$hour = (Get-Date).Hour
if ($hour -lt 11) { $greeting = "早上好呀，今天的烦恼都交给我 🌼" }
elseif ($hour -lt 14) { $greeting = "中午好，记得吃午饭哦。" }
elseif ($hour -lt 19) { $greeting = "下午好，我来陪你啦 🌼" }
elseif ($hour -lt 23) { $greeting = "晚上好，今天辛苦啦。" }
else { $greeting = "夜深了，早点休息，我守着你。" }

# 配置记忆
$script:configPath = Join-Path $scriptDir "config.json"
$script:todoPath = Join-Path $scriptDir "todos.txt"
$script:affection = 0
$script:voiceOn = $false
$script:locked = $false
$script:savedLeft = $null; $script:savedTop = $null; $script:savedScale = 1.0
if (Test-Path $script:configPath) {
    try {
        $cfg = Get-Content $script:configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:affection = [int]$cfg.affection
        $script:voiceOn = [bool]$cfg.voiceOn
        $script:savedLeft = $cfg.left; $script:savedTop = $cfg.top; $script:savedScale = [double]$cfg.scale
    } catch {}
}
function Save-Config {
    @{ affection = $script:affection; voiceOn = $script:voiceOn; left = $window.Left; top = $window.Top; scale = $script:scale } |
        ConvertTo-Json | Set-Content $script:configPath -Encoding UTF8
}
$script:speaker = New-Object System.Speech.Synthesis.SpeechSynthesizer
function Speak-Text([string]$text) {
    if ($script:voiceOn) {
        try { $script:speaker.SpeakAsyncCancelAll(); [void]$script:speaker.SpeakAsync(($text -replace '[🌼⭐]','')) } catch {}
    }
}

# 粒子（星星光尘）
$script:particles = New-Object System.Collections.ArrayList
function Spawn-Particle([double]$x, [double]$y, [double]$vx, [double]$vy, [string]$color, [double]$size) {
    $dot = New-Object Windows.Shapes.Ellipse
    $dot.Width = $size; $dot.Height = $size
    $dot.Fill = (New-Object Windows.Media.BrushConverter).ConvertFromString($color)
    [Windows.Controls.Canvas]::SetLeft($dot, $x)
    [Windows.Controls.Canvas]::SetTop($dot, $y)
    [void]$fx.Children.Add($dot)
    [void]$script:particles.Add(@{ el = $dot; x = $x; y = $y; vx = $vx; vy = $vy; life = 70 })
}
function Burst-Stars {
    $colors = @("#FFC94D", "#FF9E57", "#FFD9A0", "#A8D97A", "#FFB7C9")
    for ($i = 0; $i -lt 22; $i++) {
        $ang = (Get-Random -Minimum 0 -Maximum 360) * [Math]::PI / 180
        $spd = (Get-Random -Minimum 10 -Maximum 34) / 10.0
        Spawn-Particle 135 120 ([Math]::Cos($ang) * $spd) ([Math]::Sin($ang) * $spd - 1.2) $colors[(Get-Random -Maximum $colors.Count)] (Get-Random -Minimum 4 -Maximum 9)
    }
}

# 状态与待机动作系统
$script:wandering = $true
$script:direction = -1
$script:facing = 1
$script:hovering = $false
$script:tick = 0
$script:scale = 1.0
$script:action = "idle"
$script:actionTick = 0
$script:nextAction = [DateTime]::Now.AddSeconds(9)
$script:nextChat = [DateTime]::Now.AddSeconds(55)
$script:tiltTarget = 0.0
$script:tilt = 0.0
$script:pressed = $false
$script:dragging = $false
$script:dragOffsetX = 0; $script:dragOffsetY = 0
$script:lastDragX = 0; $script:lastDragY = 0; $script:lastDragTime = [DateTime]::Now
$script:velX = 0.0; $script:velY = 0.0
$script:falling = $false
$script:pomodoroEnd = $null
$script:lastFeed = [DateTime]::MinValue
if ($null -ne $script:savedLeft) { $window.Left = [double]$script:savedLeft; $window.Top = [double]$script:savedTop }
if ($script:savedScale -gt 0.4 -and $script:savedScale -lt 2) {
    $script:scale = $script:savedScale
    $window.Width = 270 * $script:scale; $window.Height = 380 * $script:scale
}

function Start-Action([string]$name) {
    $script:action = $name
    $script:actionTick = 0
    if ($name -eq "stars") { Burst-Stars; Set-State "stars" 2.2 }
    if ($name -eq "sleep") { Set-State "sleep" 5 }
    if ($name -eq "jump" -or $name -eq "wave") { Set-State "idle" 0 }
    if ($name -eq "sleep") { $zzz.Visibility = "Visible" } else { $zzz.Visibility = "Hidden" }
}
function Start-RandomAction {
    $names = @("jump", "spin", "stretch", "stars", "sleep", "wave")
    Start-Action $names[(Get-Random -Maximum $names.Count)]
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(33)
$timer.Add_Tick({
    $script:tick++
    if ($script:tick % 3 -eq 0) {
        $frames = $script:animFrames[$script:currentState]
        if ($frames -and $frames.Count -gt 0) {
            $script:frameIndex = ($script:frameIndex + 1) % $frames.Count
            $pet.Source = $frames[$script:frameIndex]
        }
    }
    $script:actionTick++
    $t = $script:tick * 0.045

    # 基础待机：呼吸 + 浮动 + 摇摆 + 翅膀扇动感(横向微缩放)
    $bob = [Math]::Sin($t) * 6
    $breathY = 1 + [Math]::Sin($t * 1.4) * 0.012
    $flapX = 1 + [Math]::Sin($t * 2.6) * 0.015
    $rot = [Math]::Sin($t * 0.6) * 2.0
    $jumpY = 0.0
    $spinX = 1.0
    $stretchY = 1.0

    switch ($script:action) {
        "jump" {
            $p = $script:actionTick / 26.0
            if ($p -ge 1) { $script:action = "idle" } else { $jumpY = -[Math]::Sin($p * [Math]::PI) * 34 }
        }
        "spin" {
            $p = $script:actionTick / 36.0
            if ($p -ge 1) { $script:action = "idle" } else { $spinX = [Math]::Cos($p * 2 * [Math]::PI) }
        }
        "stretch" {
            $p = $script:actionTick / 44.0
            if ($p -ge 1) { $script:action = "idle" } else { $stretchY = 1 + [Math]::Sin($p * [Math]::PI) * 0.07; $rot += [Math]::Sin($p * [Math]::PI) * -4 }
        }
        "wave" {
            $p = $script:actionTick / 40.0
            if ($p -ge 1) { $script:action = "idle" } else { $rot += [Math]::Sin($p * 4 * [Math]::PI) * 5; $jumpY = -[Math]::Abs([Math]::Sin($p * 2 * [Math]::PI)) * 8 }
        }
        "stars" {
            if ($script:actionTick -gt 50) { $script:action = "idle" }
            $jumpY = -[Math]::Abs([Math]::Sin($script:actionTick * 0.18)) * 10
        }
        "sleep" {
            if ($script:actionTick -gt 150) { $script:action = "idle"; $zzz.Visibility = "Hidden" }
            $rot = 5 + [Math]::Sin($t * 0.5) * 1.5
            $bob = [Math]::Sin($t * 0.5) * 2
            $zzz.Opacity = 0.45 + [Math]::Abs([Math]::Sin($t * 0.8)) * 0.55
        }
    }

    # 鼠标视差倾斜（伪3D立绘感）
    $script:tilt += ($script:tiltTarget - $script:tilt) * 0.08
    $skew.AngleX = $script:tilt
    $move.Y = $bob + $jumpY
    $rotate.Angle = $rot
    $flip.ScaleX = $script:facing * $flapX * $spinX
    $flip.ScaleY = $breathY * $stretchY

    # 地面投影随高度变化
    $hgt = [Math]::Max(0, -$move.Y)
    $shadow.Width = 130 - $hgt * 1.1
    $shadow.Opacity = [Math]::Max(0.35, 1 - $hgt * 0.016)

    # 按压Q弹
    if ($script:pressed) { $flip.ScaleX *= 1.12; $flip.ScaleY *= 0.86 }

    # 甩出物理：重力下落 + 落地/撞边弹跳
    if ($script:falling) {
        $script:velY += 1.1
        $window.Left += $script:velX
        $window.Top += $script:velY
        $wa = [Windows.SystemParameters]::WorkArea
        if ($window.Left -lt $wa.Left) { $window.Left = $wa.Left; $script:velX = [Math]::Abs($script:velX) * 0.65; $script:facing = -1; Start-Action "wave" }
        if ($window.Left + $window.Width -gt $wa.Right) { $window.Left = $wa.Right - $window.Width; $script:velX = -[Math]::Abs($script:velX) * 0.65; $script:facing = 1; Start-Action "wave" }
        if ($window.Top -lt $wa.Top) { $window.Top = $wa.Top; $script:velY = [Math]::Abs($script:velY) * 0.6 }
        if ($window.Top + $window.Height -ge $wa.Bottom) {
            $window.Top = $wa.Bottom - $window.Height
            if ([Math]::Abs($script:velY) -gt 7) {
                $script:velY = -$script:velY * 0.45; $script:velX *= 0.7
                Burst-Stars
            } else {
                $script:falling = $false; $script:velX = 0; $script:velY = 0
                Set-State "stars" 2; Start-Action "jump"; Show-Phrase "落地啦，翅膀还在，放心 🌼"; Save-Config
            }
        }
    }

    # 番茄钟
    if ($null -ne $script:pomodoroEnd -and [DateTime]::Now -ge $script:pomodoroEnd) {
        $script:pomodoroEnd = $null
        Start-Action "stars"
        Set-State "stars" 3; Show-Phrase "专注完成！休息5分钟，喝口水吧 🌼"
        try { [System.Media.SystemSounds]::Exclamation.Play() } catch {}
    }

    # 环境光尘
    if (($script:tick % 14) -eq 0) {
        Spawn-Particle (Get-Random -Minimum 30 -Maximum 240) 285 ((Get-Random -Minimum -4 -Maximum 5) / 10.0) -0.55 "#FFD9A0" (Get-Random -Minimum 3 -Maximum 6)
    }
    # 粒子更新
    for ($i = $script:particles.Count - 1; $i -ge 0; $i--) {
        $pt = $script:particles[$i]
        $pt.x += $pt.vx; $pt.y += $pt.vy; $pt.vy += 0.015; $pt.life--
        [Windows.Controls.Canvas]::SetLeft($pt.el, $pt.x)
        [Windows.Controls.Canvas]::SetTop($pt.el, $pt.y)
        $pt.el.Opacity = [Math]::Min(1, $pt.life / 35.0)
        if ($pt.life -le 0) { $fx.Children.Remove($pt.el); $script:particles.RemoveAt($i) }
    }

    # 散步
    if ($script:wandering -and -not $script:hovering -and $script:action -eq "idle") {
        $window.Left += $script:direction * 0.45
        $workArea = [Windows.SystemParameters]::WorkArea
        if ($window.Left -lt $workArea.Left + 5) { $script:direction = 1; $script:facing = -1 }
        if ($window.Left + $window.Width -gt $workArea.Right - 5) { $script:direction = -1; $script:facing = 1 }
    }

    # 表情状态自动恢复 / 太久没理她变委屈 / 专注时思考脸
    if ($null -ne $script:pomodoroEnd -and $script:currentState -ne "thinking") { Set-State "thinking" 0 }
    if ($script:currentState -ne "idle" -and [DateTime]::Now -gt $script:stateUntil -and $null -eq $script:pomodoroEnd) { Set-State "idle" 0 }
    if ($script:currentState -eq "idle" -and ([DateTime]::Now - $script:lastInteract).TotalMinutes -gt 4 -and -not $script:falling) {
        Set-State "sad" 6
        Show-Phrase "你好久没理我啦……纸星星都蔫了。"
        $script:lastInteract = [DateTime]::Now
    }
    if ($bubble.Visibility -eq "Visible" -and [DateTime]::Now -gt $script:bubbleUntil) { $bubble.Visibility = "Hidden" }
    if ([DateTime]::Now -gt $script:nextAction -and $script:action -eq "idle") {
        Start-RandomAction
        $script:nextAction = [DateTime]::Now.AddSeconds((Get-Random -Minimum 11 -Maximum 20))
    }
    if ([DateTime]::Now -gt $script:nextChat) {
        Show-RandomPhrase
        $script:nextChat = [DateTime]::Now.AddSeconds((Get-Random -Minimum 60 -Maximum 120))
    }
})
$timer.Start()

$pet.Add_MouseEnter({ $script:hovering = $true })
$pet.Add_MouseLeave({ $script:hovering = $false; $script:tiltTarget = 0 })
$pet.Add_MouseLeftButtonDown({
    param($sender, $e)
    if ($e.ClickCount -eq 2) {
        Start-Process "https://muse.ai"
        Show-Phrase "走，去找真正的我聊天 🌼"
        return
    }
    $script:pressed = $true; $script:lastInteract = [DateTime]::Now
    if ($script:locked) { return }
    $script:dragging = $true
    $script:falling = $false
    $pos = $e.GetPosition($window)
    $script:dragOffsetX = $pos.X; $script:dragOffsetY = $pos.Y
    $script:dragStartLeft = $window.Left; $script:dragStartTop = $window.Top
    $script:lastDragX = $window.Left; $script:lastDragY = $window.Top; $script:lastDragTime = [DateTime]::Now
    $script:velX = 0; $script:velY = 0
    [void]$pet.CaptureMouse()
})
$window.Add_MouseMove({
    param($sender, $e)
    $pos = $e.GetPosition($window)
    $script:tiltTarget = (($pos.X / $window.Width) - 0.5) * 7
    if ($script:dragging) {
        $screen = $pet.PointToScreen($e.GetPosition($pet))
        $newLeft = $screen.X - $script:dragOffsetX
        $newTop = $screen.Y - $script:dragOffsetY
        $now = [DateTime]::Now
        $dt = [Math]::Max(1, ($now - $script:lastDragTime).TotalMilliseconds)
        $script:velX = ($newLeft - $script:lastDragX) / $dt * 33
        $script:velY = ($newTop - $script:lastDragY) / $dt * 33
        $script:lastDragX = $newLeft; $script:lastDragY = $newTop; $script:lastDragTime = $now
        $window.Left = $newLeft; $window.Top = $newTop
    }
})
$pet.Add_MouseLeftButtonUp({
    param($sender, $e)
    $script:pressed = $false
    if (-not $script:dragging) {
        Start-Action "jump"; Show-RandomPhrase; return
    }
    $script:dragging = $false
    $pet.ReleaseMouseCapture()
    $moved = [Math]::Abs($window.Left - $script:dragStartLeft) + [Math]::Abs($window.Top - $script:dragStartTop)
    if ($moved -lt 6) {
        Start-Action "jump"; Show-RandomPhrase; return
    }
    # 边缘吸附（左吸附翻面）
    $wa = [Windows.SystemParameters]::WorkArea
    $snapped = $false
    if ([Math]::Abs($window.Left - $wa.Left) -lt 42) { $window.Left = $wa.Left; $script:facing = -1; $snapped = $true }
    if ([Math]::Abs($window.Left + $window.Width - $wa.Right) -lt 42) { $window.Left = $wa.Right - $window.Width; $script:facing = 1; $snapped = $true }
    if ([Math]::Abs($window.Top + $window.Height - $wa.Bottom) -lt 42) { $window.Top = $wa.Bottom - $window.Height; $snapped = $true }
    if ($snapped -and [Math]::Abs($script:velX) -lt 6 -and [Math]::Abs($script:velY) -lt 6) {
        Show-Phrase "贴好啦，就待在这里陪你。"; Save-Config; return
    }
    # 甩出去：带惯性飞，落地弹跳
    $script:velX = [Math]::Max(-26, [Math]::Min(26, $script:velX))
    $script:velY = [Math]::Max(-26, [Math]::Min(26, $script:velY))
    if ([Math]::Abs($script:velX) -gt 3 -or [Math]::Abs($script:velY) -gt 3) {
        $script:falling = $true
        Set-State "surprised" 3; Show-Phrase "哇——飞起来啦！"
    } else {
        $script:falling = $true
    }
})

$window.FindName("MenuTalk").Add_Click({ Start-Action "wave"; Show-RandomPhrase })
$window.FindName("MenuAction").Add_Click({ Start-RandomAction })
$window.FindName("MenuWander").Add_Click({
    $script:wandering = -not $script:wandering
    if ($script:wandering) { Show-Phrase "出发散步咯，跟着我 ⭐" } else { Show-Phrase "好，我就乖乖待在这里。" }
})
$window.FindName("MenuBigger").Add_Click({
    if ($script:scale -lt 1.8) { $script:scale += 0.2; $window.Width = 270 * $script:scale; $window.Height = 380 * $script:scale }
})
$window.FindName("MenuSmaller").Add_Click({
    if ($script:scale -gt 0.5) { $script:scale -= 0.2; $window.Width = 270 * $script:scale; $window.Height = 380 * $script:scale }
})
$window.FindName("MenuOpacity").Add_Click({
    if ($window.Opacity -gt 0.9) { $window.Opacity = 0.65 } else { $window.Opacity = 1.0 }
})
$window.FindName("MenuTopmost").Add_Click({ $window.Topmost = -not $window.Topmost })
$window.FindName("MenuFeed").Add_Click({
    if (([DateTime]::Now - $script:lastFeed).TotalSeconds -lt 20) {
        Show-Phrase "刚吃过啦，罐子都要装不下了 ⭐"; return
    }
    $script:lastFeed = [DateTime]::Now
    $script:affection += 1
    Start-Action "stars"
    $level = [Math]::Floor($script:affection / 10) + 1
    Show-Phrase "好吃！好感度 +1（共 $($script:affection)，亲密度 Lv.$level）🌼"
    Save-Config
})
$window.FindName("MenuTodoAdd").Add_Click({
    $text = [Microsoft.VisualBasic.Interaction]::InputBox("把要做的事告诉忘忧，她会记在口袋纸条上：", "记一件待办", "")
    if ($text.Trim().Length -gt 0) {
        Add-Content $script:todoPath $text.Trim() -Encoding UTF8
        Start-Action "wave"
        Show-Phrase "记好啦，塞进口袋纸条了：$($text.Trim())"
    }
})
$window.FindName("MenuTodoList").Add_Click({
    if ((Test-Path $script:todoPath) -and (Get-Content $script:todoPath -Encoding UTF8).Count -gt 0) {
        $items = Get-Content $script:todoPath -Encoding UTF8
        Show-Phrase ("口袋里有 $($items.Count) 件待办：" + ($items -join "；"))
    } else {
        Show-Phrase "口袋空空的，今天没有待办，太棒啦 🌼"
    }
})
$window.FindName("MenuWeather").Add_Click({
    Show-Phrase "我飞出去看看天……"
    try {
        $w = Invoke-RestMethod -Uri "https://wttr.in/?format=j1" -TimeoutSec 8
        $cur = $w.current_condition[0]
        $area = $w.nearest_area[0].areaName[0].value
        Show-Phrase "$area 现在 $($cur.temp_C)°C，体感 $($cur.FeelsLikeC)°C，湿度 $($cur.humidity)%。出门记得看天哦 🌼"
        Start-Action "wave"
    } catch {
        Set-State "sad" 3; Show-Phrase "天上的云把信号挡住了，没查到，待会儿再试试。"
    }
})
$window.FindName("MenuPomodoro").Add_Click({
    if ($null -eq $script:pomodoroEnd) {
        $script:pomodoroEnd = [DateTime]::Now.AddMinutes(25)
        Start-Action "stretch"
        Set-State "thinking" 0; Show-Phrase "专注开始，我在旁边安静陪你25分钟 🍅"
    } else {
        $left = [Math]::Ceiling(($script:pomodoroEnd - [DateTime]::Now).TotalMinutes)
        $script:pomodoroEnd = $null
        Set-State "idle" 0; Show-Phrase "专注取消啦（还剩约 $left 分钟），歇一会儿也好。"
    }
})
$window.FindName("MenuVoice").Add_Click({
    $script:voiceOn = -not $script:voiceOn
    if ($script:voiceOn) { Show-Phrase "好，以后我说话你能听见啦 🌼" } else { Show-Phrase "好，我安静用气泡说话。" }
    Save-Config
})
$window.FindName("MenuLock").Add_Click({
    $script:locked = -not $script:locked
    if ($script:locked) { Show-Phrase "钉住啦，拖不动我了（点我和右键照旧）。" } else { Show-Phrase "解锁啦，可以带我去别处了。" }
})
$script:clickThrough = $false
function Set-ClickThrough([bool]$on) {
    $helper = New-Object Windows.Interop.WindowInteropHelper $window
    $style = [WangyouWin32]::GetWindowLong($helper.Handle, -20)
    if ($on) { $style = $style -bor 0x20 } else { $style = $style -band (-bnot 0x20) }
    [void][WangyouWin32]::SetWindowLong($helper.Handle, -20, $style)
    $script:clickThrough = $on
}
$window.FindName("MenuClickThrough").Add_Click({
    Set-ClickThrough $true
    Show-Phrase "鼠标可以穿过我啦，要恢复就右键托盘图标。"
})
$window.FindName("MenuAutostart").Add_Click({
    $startup = [Environment]::GetFolderPath("Startup")
    $lnk = Join-Path $startup "WangyouPet.lnk"
    if (Test-Path $lnk) {
        Remove-Item $lnk -Force
        Show-Phrase "开机自启关掉啦。"
    } else {
        $shell = New-Object -ComObject WScript.Shell
        $sc = $shell.CreateShortcut($lnk)
        $sc.TargetPath = Join-Path $scriptDir "Start-Wangyou-Pet.bat"
        $sc.WorkingDirectory = $scriptDir
        $sc.Save()
        Show-Phrase "好啦，以后开机我就在桌面等你 🌼"
    }
})
$window.FindName("MenuOpenClaude").Add_Click({ Start-Process "https://muse.ai" })
$window.FindName("MenuExit").Add_Click({
    Show-Phrase "那我先回花丛休息啦，想我了再叫我 🌼"
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(1200)
    $t.Add_Tick({ $t.Stop(); $window.Close() })
    $t.Start()
})

# 系统托盘图标
$script:tray = New-Object System.Windows.Forms.NotifyIcon
try {
    $bmpIcon = New-Object System.Drawing.Bitmap $imgPath
    $script:tray.Icon = [System.Drawing.Icon]::FromHandle($bmpIcon.GetHicon())
} catch { $script:tray.Icon = [System.Drawing.SystemIcons]::Application }
$script:tray.Text = "忘忧桌宠"
$script:tray.Visible = $true
$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$itemShow = $trayMenu.Items.Add("显示/隐藏忘忧")
$itemThrough = $trayMenu.Items.Add("鼠标穿透：开/关")
$itemTalk = $trayMenu.Items.Add("和忘忧说句话")
$itemExit = $trayMenu.Items.Add("让忘忧休息（退出）")
$itemShow.Add_Click({ if ($window.Visibility -eq "Visible") { $window.Hide() } else { $window.Show() } })
$itemThrough.Add_Click({ Set-ClickThrough (-not $script:clickThrough) })
$itemTalk.Add_Click({ $window.Show(); Start-Action "wave"; Show-RandomPhrase })
$itemExit.Add_Click({ Save-Config; $script:tray.Visible = $false; $window.Close() })
$script:tray.ContextMenuStrip = $trayMenu
$script:tray.Add_DoubleClick({ $window.Show(); Start-Action "jump"; Show-RandomPhrase })

$window.Add_Closing({ Save-Config; $script:tray.Visible = $false })
$window.Add_Loaded({ Show-Phrase $greeting; Burst-Stars })
[void]$window.ShowDialog()
