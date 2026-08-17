param(
    [switch]$Demo,
    [switch]$SelfTest,
    [switch]$SmokeTest,
    [switch]$CheckLive,
    [string]$RenderPreview
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Net.Http

$Invariant = [Globalization.CultureInfo]::InvariantCulture

function ConvertTo-Number {
    param([object]$Value)
    return [double]::Parse([string]$Value, $Invariant)
}

function Format-CryptoPrice {
    param([double]$Price)
    $Culture = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    if ($Price -ge 1000) {
        return $Price.ToString('N2', $Culture)
    }
    if ($Price -ge 1) {
        return $Price.ToString('0.0000', $Culture).TrimEnd('0').TrimEnd('.')
    }
    if ($Price -ge 0.01) {
        return $Price.ToString('0.00000', $Culture).TrimEnd('0').TrimEnd('.')
    }
    return $Price.ToString('0.00000000', $Culture).TrimEnd('0').TrimEnd('.')
}

function Get-MarketDirection {
    param(
        [double]$ChangePct,
        [double]$FlatThresholdPct = 0.15
    )
    if ([double]::IsNaN($ChangePct) -or [double]::IsInfinity($ChangePct)) {
        return 'idle'
    }
    if ([Math]::Abs($ChangePct) -lt $FlatThresholdPct) {
        return 'flat'
    }
    if ($ChangePct -gt 0) {
        return 'up'
    }
    return 'down'
}

function ConvertFrom-BinanceTicker {
    param(
        [string]$Json,
        [string]$Symbol
    )
    $Payload = $Json | ConvertFrom-Json
    $Price = ConvertTo-Number $Payload.lastPrice
    $Change = ConvertTo-Number $Payload.priceChangePercent
    if ($Price -le 0 -or [double]::IsNaN($Price) -or [double]::IsInfinity($Price)) {
        throw 'Binance 返回了无效价格'
    }
    return [pscustomobject]@{
        Symbol    = $Symbol
        Price     = $Price
        ChangePct = $Change
        Provider  = 'Binance'
        Timestamp = [DateTime]::Now
    }
}

function ConvertFrom-OkxTicker {
    param(
        [string]$Json,
        [string]$Symbol
    )
    $Payload = $Json | ConvertFrom-Json
    if ($Payload.code -ne '0' -or $null -eq $Payload.data -or $Payload.data.Count -eq 0) {
        throw $(if ($Payload.msg) { [string]$Payload.msg } else { 'OKX 返回为空' })
    }
    $Price = ConvertTo-Number $Payload.data[0].last
    $Open24h = ConvertTo-Number $Payload.data[0].open24h
    if ($Price -le 0 -or $Open24h -le 0) {
        throw 'OKX 返回了无效价格'
    }
    return [pscustomobject]@{
        Symbol    = $Symbol
        Price     = $Price
        ChangePct = ($Price - $Open24h) / $Open24h * 100
        Provider  = 'OKX'
        Timestamp = [DateTime]::Now
    }
}

function Invoke-SelfTest {
    $Binance = ConvertFrom-BinanceTicker '{"lastPrice":"63364.01","priceChangePercent":"0.380"}' 'BTC/USDT'
    if ($Binance.Provider -ne 'Binance' -or [Math]::Abs($Binance.Price - 63364.01) -gt 0.000001) {
        throw 'Binance 解析自测失败'
    }
    $Okx = ConvertFrom-OkxTicker '{"code":"0","data":[{"last":"63366.5","open24h":"63121.9"}]}' 'BTC/USDT'
    if ($Okx.Provider -ne 'OKX' -or $Okx.ChangePct -le 0) {
        throw 'OKX 解析自测失败'
    }
    if ((Format-CryptoPrice 63364.01) -ne '63,364.01') {
        throw '价格格式自测失败'
    }
    if ((Get-MarketDirection 0.16) -ne 'up' -or (Get-MarketDirection -0.16) -ne 'down' -or (Get-MarketDirection 0.10) -ne 'flat') {
        throw '涨跌判断自测失败'
    }
    Write-Output 'SELF_TEST_OK'
}

if ($SelfTest) {
    Invoke-SelfTest
    exit 0
}

if ($CheckLive) {
    $CheckClient = New-Object Net.Http.HttpClient
    $CheckClient.Timeout = [TimeSpan]::FromSeconds(5)
    $CheckClient.DefaultRequestHeaders.UserAgent.ParseAdd('CryptoBull/1.0 (read-only desktop ticker)')
    try {
        try {
            $CheckJson = $CheckClient.GetStringAsync('https://data-api.binance.vision/api/v3/ticker/24hr?symbol=BTCUSDT').GetAwaiter().GetResult()
            $CheckTicker = ConvertFrom-BinanceTicker $CheckJson 'BTC/USDT'
        }
        catch {
            $CheckJson = $CheckClient.GetStringAsync('https://www.okx.com/api/v5/market/ticker?instId=BTC-USDT').GetAwaiter().GetResult()
            $CheckTicker = ConvertFrom-OkxTicker $CheckJson 'BTC/USDT'
        }
        Write-Output ('LIVE_OK {0} {1} {2}' -f $CheckTicker.Provider, $CheckTicker.Symbol, (Format-CryptoPrice $CheckTicker.Price))
    }
    finally {
        $CheckClient.Dispose()
    }
    exit 0
}

$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        x:Name="MainWindow"
        Title="币圈牛"
        Width="340"
        Height="340"
        WindowStyle="None"
        ResizeMode="NoResize"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="False"
        FontFamily="Microsoft YaHei UI">
    <Grid x:Name="ScaleRoot" Width="340" Height="340" HorizontalAlignment="Left" VerticalAlignment="Top">
        <Grid.RowDefinitions>
            <RowDefinition Height="112"/>
            <RowDefinition x:Name="MascotRow" Height="208"/>
            <RowDefinition Height="20"/>
        </Grid.RowDefinitions>

        <Grid Grid.Row="0" Margin="8,7,8,0">
            <Border Margin="4,4,0,0" CornerRadius="14" Background="#C9000000"/>
            <Border x:Name="PricePanel" Margin="0,0,4,4" CornerRadius="14"
                    Background="#F2141925" BorderBrush="#FF333B50" BorderThickness="1">
                <Grid Margin="15,10,15,8">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="25"/>
                        <RowDefinition Height="42"/>
                        <RowDefinition Height="24"/>
                    </Grid.RowDefinitions>
                    <Grid Grid.Row="0">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <Ellipse x:Name="SourceDot" Width="8" Height="8" Fill="#FFFFB44A" VerticalAlignment="Center"/>
                        <TextBlock x:Name="SymbolText" Grid.Column="1" Margin="8,0,0,0" Text="BTC/USDT"
                                   Foreground="#FFF5F7FB" FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                        <TextBlock x:Name="ProviderText" Grid.Column="2" Text="自动" Foreground="#FF9AA5B7"
                                   FontSize="9" VerticalAlignment="Center"/>
                    </Grid>
                    <Grid Grid.Row="1">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <TextBlock x:Name="PriceText" Text="--" Foreground="#FFF5F7FB" FontSize="24"
                                   FontWeight="Bold" VerticalAlignment="Center"/>
                        <TextBlock x:Name="ChangeText" Grid.Column="1" Text="等待行情" Foreground="#FF9AA5B7"
                                   FontSize="13" FontWeight="SemiBold" VerticalAlignment="Center"/>
                    </Grid>
                    <Grid Grid.Row="2">
                        <TextBlock x:Name="StatusText" Text="只读现货行情 · 无需 API Key" Foreground="#FF9AA5B7"
                                   FontSize="9" VerticalAlignment="Center"/>
                        <TextBlock x:Name="MoreText" Text="5s  ⋯" Foreground="#FF9AA5B7" FontSize="10"
                                   FontWeight="Bold" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </Grid>
                </Grid>
            </Border>
        </Grid>

        <Grid x:Name="MascotArea" Grid.Row="1">
            <Border x:Name="BubbleBorder" Width="98" Height="31" CornerRadius="11"
                    Background="#F2141925" BorderBrush="#FFFFB44A" BorderThickness="1"
                    HorizontalAlignment="Center" VerticalAlignment="Top">
                <TextBlock x:Name="BubbleText" Text="盯盘中" Foreground="#FFFFB44A" FontSize="11"
                           FontWeight="SemiBold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>

            <Canvas x:Name="BullCanvas" Width="170" Height="135" HorizontalAlignment="Center"
                    VerticalAlignment="Top" Margin="0,22,0,0">
                <Canvas.RenderTransform>
                    <TranslateTransform x:Name="BullTransform" Y="0"/>
                </Canvas.RenderTransform>

                <Ellipse Canvas.Left="36" Canvas.Top="117" Width="98" Height="13" Fill="#AA090B10"/>

                <Rectangle x:Name="Confetti1" Canvas.Left="20" Canvas.Top="23" Width="7" Height="3" Fill="#FFFF5F6D"/>
                <Rectangle x:Name="Confetti2" Canvas.Left="142" Canvas.Top="31" Width="7" Height="3" Fill="#FFFFB44A"/>
                <Rectangle x:Name="Confetti3" Canvas.Left="23" Canvas.Top="65" Width="7" Height="3" Fill="#FF7CE7FF"/>

                <TextBlock x:Name="SleepZ" Canvas.Left="136" Canvas.Top="15" Text="Zᶻ" Foreground="#FF83A8FF"
                           FontSize="20" FontWeight="Bold" Visibility="Collapsed"/>
                <TextBlock x:Name="ErrorMark" Canvas.Left="142" Canvas.Top="29" Text="?" Foreground="#FFFF5F6D"
                           FontSize="26" FontWeight="Bold" Visibility="Collapsed"/>

                <Path Data="M122,78 C143,68 150,84 158,76" Stroke="#FF8F4C29" StrokeThickness="4"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Ellipse Canvas.Left="151" Canvas.Top="71" Width="11" Height="11" Fill="#FF4C2C25"/>

                <Ellipse Canvas.Left="42" Canvas.Top="63" Width="88" Height="56" Fill="#FFBD7138"
                         Stroke="#FF8F4C29" StrokeThickness="2"/>
                <Rectangle Canvas.Left="53" Canvas.Top="96" Width="17" Height="34" RadiusX="7" RadiusY="7" Fill="#FF8F4C29"/>
                <Rectangle Canvas.Left="103" Canvas.Top="96" Width="17" Height="34" RadiusX="7" RadiusY="7" Fill="#FF8F4C29"/>
                <Line X1="54" Y1="126" X2="69" Y2="126" Stroke="#FF4C2C25" StrokeThickness="4" StrokeStartLineCap="Round"/>
                <Line X1="104" Y1="126" X2="119" Y2="126" Stroke="#FF4C2C25" StrokeThickness="4" StrokeStartLineCap="Round"/>

                <Path Data="M60,47 C46,27 38,34 42,18" Stroke="#FFF4D7A0" StrokeThickness="5"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M111,47 C125,27 133,34 129,18" Stroke="#FFF4D7A0" StrokeThickness="5"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M56,50 L32,38 L43,59 Z" Fill="#FF8F4C29"/>
                <Path Data="M114,50 L138,38 L127,59 Z" Fill="#FF8F4C29"/>
                <Ellipse Canvas.Left="50" Canvas.Top="33" Width="70" Height="61" Fill="#FFBD7138"
                         Stroke="#FF8F4C29" StrokeThickness="2"/>
                <Ellipse Canvas.Left="60" Canvas.Top="65" Width="50" Height="27" Fill="#FFD99A69"/>

                <Ellipse Canvas.Left="62" Canvas.Top="50" Width="13" Height="13" Fill="#FFFFF7E8"/>
                <Ellipse Canvas.Left="96" Canvas.Top="50" Width="13" Height="13" Fill="#FFFFF7E8"/>
                <Ellipse x:Name="LeftPupil" Canvas.Left="67" Canvas.Top="54" Width="6" Height="7" Fill="#FF251817"/>
                <Ellipse x:Name="RightPupil" Canvas.Left="101" Canvas.Top="54" Width="6" Height="7" Fill="#FF251817"/>
                <Ellipse Canvas.Left="70" Canvas.Top="75" Width="5" Height="5" Fill="#FF8F4C29"/>
                <Ellipse Canvas.Left="96" Canvas.Top="75" Width="5" Height="5" Fill="#FF8F4C29"/>
                <Path x:Name="SmileMouth" Data="M74,82 Q85,92 97,82" Stroke="#FF4C2521" StrokeThickness="2" Fill="Transparent"/>
                <Path x:Name="SadMouth" Data="M75,90 Q85,80 96,90" Stroke="#FF4C2521" StrokeThickness="2"
                      Fill="Transparent" Visibility="Collapsed"/>
                <Path x:Name="Tear" Data="M112,62 L117,73 L107,73 Z" Fill="#FF6FD5FF" Visibility="Collapsed"/>
            </Canvas>

        </Grid>
        <TextBlock Grid.Row="2" Text="拖动位置 · 右键设置 · 双击收起" Foreground="#FF778196" FontSize="8"
                   HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Grid>
</Window>
'@

$Xml = [xml]$Xaml
$Reader = New-Object System.Xml.XmlNodeReader $Xml
$Window = [Windows.Markup.XamlReader]::Load($Reader)

$Names = @(
    'ScaleRoot', 'MascotRow', 'MascotArea', 'PricePanel', 'SourceDot', 'SymbolText',
    'ProviderText', 'PriceText', 'ChangeText', 'StatusText', 'MoreText', 'BubbleBorder',
    'BubbleText', 'BullCanvas', 'BullTransform', 'Confetti1', 'Confetti2', 'Confetti3',
    'SleepZ', 'ErrorMark', 'LeftPupil', 'RightPupil', 'SmileMouth', 'SadMouth', 'Tear'
)
foreach ($Name in $Names) {
    Set-Variable -Name $Name -Value $Window.FindName($Name) -Scope Script
}

$Symbols = @('BTC/USDT', 'ETH/USDT', 'SOL/USDT', 'BNB/USDT', 'XRP/USDT', 'DOGE/USDT', 'ADA/USDT', 'TRX/USDT')
$DemoBase = @{
    'BTC/USDT' = 63360.0
    'ETH/USDT' = 2865.0
    'SOL/USDT' = 138.5
    'BNB/USDT' = 621.0
    'XRP/USDT' = 0.758
    'DOGE/USDT' = 0.191
    'ADA/USDT' = 0.432
    'TRX/USDT' = 0.312
}

$State = @{
    Symbol         = 'BTC/USDT'
    Source         = $(if ($Demo -or $SmokeTest) { '演示' } else { '自动' })
    Interval       = 5
    Scale          = 1.0
    Compact        = $false
    Paused         = $false
    Sound          = $true
    DomesticColors = $true
    Fetching       = $false
    FetchTask      = $null
    ActiveProvider = $null
    NextFetch      = [DateTime]::MinValue
    Ticker         = $null
    PreviousPrice  = $null
    Direction      = 'idle'
    Error          = ''
    Phase          = 0.0
    WalkPosition   = 3.0
    LastAnimation  = [DateTime]::UtcNow
    LastMood       = ''
    NextBullCall   = [DateTime]::MinValue
    BullCallUntil  = [DateTime]::MinValue
    NextMamaCall   = [DateTime]::MinValue
    MamaCallUntil  = [DateTime]::MinValue
    DemoStep       = 0
    Closed         = $false
}

$HttpClient = New-Object Net.Http.HttpClient
$HttpClient.Timeout = [TimeSpan]::FromSeconds(5)
$HttpClient.DefaultRequestHeaders.UserAgent.ParseAdd('CryptoBull/1.0 (read-only desktop ticker)')

$AppDirectory = Split-Path -Parent $MyInvocation.MyCommand.Path
$BullFrames = New-Object Collections.Generic.List[Windows.Controls.Image]
$script:BullCallPlayer = New-Object Windows.Media.MediaPlayer
$script:MamaCallPlayer = New-Object Windows.Media.MediaPlayer

function Initialize-EffectAudio {
    $BullCallAudioPath = Join-Path $AppDirectory 'assets\bull-callout-niulai.mp3'
    $MamaCallAudioPath = Join-Path $AppDirectory 'assets\bull-callout-mama.mp3'
    foreach ($Audio in @(@($BullCallPlayer, $BullCallAudioPath, '牛来'), @($MamaCallPlayer, $MamaCallAudioPath, '妈妈'))) {
        if (-not (Test-Path -LiteralPath $Audio[1])) {
            throw "缺少$($Audio[2])音效：$($Audio[1])"
        }
        $Audio[0].Open([Uri]::new($Audio[1], [UriKind]::Absolute))
        $Audio[0].Volume = 0.9
    }
}

function Play-EffectAudio {
    param([object]$Player)
    if (-not $State.Sound) {
        return
    }
    try {
        $Player.Stop()
        $Player.Position = [TimeSpan]::Zero
        $Player.Play()
    }
    catch {
    }
}

function Initialize-BullSprites {
    $BullCanvas.Children.Clear()
    $BullCanvas.Width = 210
    $BullCanvas.Height = 180
    $BullCanvas.Margin = New-Object Windows.Thickness(0, 24, 0, 0)
    for ($Index = 1; $Index -le 11; $Index++) {
        $SpritePath = Join-Path $AppDirectory ("assets\bull-walk-{0:D2}.png" -f $Index)
        if (-not (Test-Path -LiteralPath $SpritePath)) {
            throw "缺少牛动画图片：$SpritePath"
        }
        $Bitmap = New-Object Windows.Media.Imaging.BitmapImage
        $Bitmap.BeginInit()
        $Bitmap.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $Bitmap.UriSource = New-Object Uri($SpritePath, [UriKind]::Absolute)
        $Bitmap.EndInit()
        $Bitmap.Freeze()

        $Image = New-Object Windows.Controls.Image
        $Image.Source = $Bitmap
        $Image.Width = 190
        $Image.Height = 185
        $Image.Stretch = [Windows.Media.Stretch]::Uniform
        $Image.Visibility = $(if ($Index -eq 6) { 'Visible' } else { 'Collapsed' })
        [Windows.Controls.Canvas]::SetLeft($Image, 10)
        [Windows.Controls.Canvas]::SetTop($Image, -7)
        [Windows.Media.RenderOptions]::SetBitmapScalingMode($Image, [Windows.Media.BitmapScalingMode]::HighQuality)
        [void]$BullCanvas.Children.Add($Image)
        $BullFrames.Add($Image)
    }

    $CalloutPath = Join-Path $AppDirectory 'assets\bull-callout-niulai.png'
    if (-not (Test-Path -LiteralPath $CalloutPath)) {
        throw "缺少牛来特效图片：$CalloutPath"
    }
    $CalloutBitmap = New-Object Windows.Media.Imaging.BitmapImage
    $CalloutBitmap.BeginInit()
    $CalloutBitmap.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $CalloutBitmap.UriSource = New-Object Uri($CalloutPath, [UriKind]::Absolute)
    $CalloutBitmap.EndInit()
    $CalloutBitmap.Freeze()

    $script:BullCallout = New-Object Windows.Controls.Image
    $BullCallout.Source = $CalloutBitmap
    $BullCallout.Width = 118
    $BullCallout.Height = 96
    $BullCallout.Stretch = [Windows.Media.Stretch]::Uniform
    $BullCallout.Visibility = 'Collapsed'
    $BullCallout.IsHitTestVisible = $false
    $BullCallout.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5)
    $script:BullCalloutScale = New-Object Windows.Media.ScaleTransform(1.0, 1.0)
    $BullCallout.RenderTransform = $BullCalloutScale
    [Windows.Controls.Canvas]::SetLeft($BullCallout, 91)
    [Windows.Controls.Canvas]::SetTop($BullCallout, -8)
    [void]$BullCanvas.Children.Add($BullCallout)

    $MamaCalloutPath = Join-Path $AppDirectory 'assets\bull-callout-mama.png'
    if (-not (Test-Path -LiteralPath $MamaCalloutPath)) {
        throw "缺少妈妈特效图片：$MamaCalloutPath"
    }
    $MamaCalloutBitmap = New-Object Windows.Media.Imaging.BitmapImage
    $MamaCalloutBitmap.BeginInit()
    $MamaCalloutBitmap.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $MamaCalloutBitmap.UriSource = New-Object Uri($MamaCalloutPath, [UriKind]::Absolute)
    $MamaCalloutBitmap.EndInit()
    $MamaCalloutBitmap.Freeze()

    $script:MamaCallout = New-Object Windows.Controls.Image
    $MamaCallout.Source = $MamaCalloutBitmap
    $MamaCallout.Width = 112
    $MamaCallout.Height = 112
    $MamaCallout.Stretch = [Windows.Media.Stretch]::Uniform
    $MamaCallout.Visibility = 'Collapsed'
    $MamaCallout.IsHitTestVisible = $false
    $MamaCallout.RenderTransformOrigin = New-Object Windows.Point(0.5, 0.5)
    $script:MamaCalloutScale = New-Object Windows.Media.ScaleTransform(1.0, 1.0)
    $MamaCallout.RenderTransform = $MamaCalloutScale
    [Windows.Controls.Canvas]::SetLeft($MamaCallout, 94)
    [Windows.Controls.Canvas]::SetTop($MamaCallout, -14)
    [void]$BullCanvas.Children.Add($MamaCallout)

    $script:SleepZ = New-Object Windows.Controls.TextBlock
    $SleepZ.Text = 'Zᶻ'
    $SleepZ.Foreground = Get-Brush '#FF83A8FF'
    $SleepZ.FontSize = 20
    $SleepZ.FontWeight = [Windows.FontWeights]::Bold
    [Windows.Controls.Canvas]::SetLeft($SleepZ, 137)
    [Windows.Controls.Canvas]::SetTop($SleepZ, 14)
    [void]$BullCanvas.Children.Add($SleepZ)

    $script:ErrorMark = New-Object Windows.Controls.TextBlock
    $ErrorMark.Text = '?'
    $ErrorMark.Foreground = Get-Brush '#FFFF5F6D'
    $ErrorMark.FontSize = 26
    $ErrorMark.FontWeight = [Windows.FontWeights]::Bold
    [Windows.Controls.Canvas]::SetLeft($ErrorMark, 145)
    [Windows.Controls.Canvas]::SetTop($ErrorMark, 27)
    [void]$BullCanvas.Children.Add($ErrorMark)
}

function Get-Brush {
    param([string]$Hex)
    return [Windows.Media.BrushConverter]::new().ConvertFromString($Hex)
}

function Get-TrendColors {
    if ($State.DomesticColors) {
        return @('#FFFF5F6D', '#FF30D18B')
    }
    return @('#FF30D18B', '#FFFF5F6D')
}

function Set-CheckedItems {
    param(
        [Collections.IEnumerable]$Items,
        [object]$Value
    )
    foreach ($Item in $Items) {
        if ($null -ne $Item.Tag) {
            $Item.IsChecked = ([string]$Item.Tag -eq [string]$Value)
        }
    }
}

function Update-StaticUi {
    $Colors = Get-TrendColors
    $UpColor = $Colors[0]
    $DownColor = $Colors[1]
    $SymbolText.Text = $State.Symbol
    $ProviderText.Text = $(if ($State.Ticker) { $State.Ticker.Provider } else { $State.Source })
    $MoreText.Text = "$($State.Interval)s  ⋯"

    if ($State.Ticker) {
        $PriceText.Text = Format-CryptoPrice ([double]$State.Ticker.Price)
        $Change = [double]$State.Ticker.ChangePct
        $ChangeText.Text = '{0:+0.00;-0.00;0.00}% · 24h' -f $Change
        $ChangeText.Foreground = Get-Brush $(if ($Change -gt 0) { $UpColor } elseif ($Change -lt 0) { $DownColor } else { '#FF9AA5B7' })
    }
    else {
        $PriceText.Text = '--'
        $ChangeText.Text = '等待行情'
        $ChangeText.Foreground = Get-Brush '#FF9AA5B7'
    }

    if ($State.Error) {
        $StatusText.Text = '连接失败 · 右键可切换行情源'
        $StatusText.ToolTip = $State.Error
        $SourceDot.Fill = Get-Brush '#FFFF5F6D'
    }
    elseif ($State.Paused) {
        $StatusText.Text = '已暂停'
        $StatusText.ToolTip = $null
        $SourceDot.Fill = Get-Brush '#FFFFB44A'
    }
    elseif ($State.Fetching) {
        $StatusText.Text = '正在刷新…'
        $StatusText.ToolTip = $null
        $SourceDot.Fill = Get-Brush '#FFFFB44A'
    }
    elseif ($State.Ticker) {
        $Age = [Math]::Max(0, [int]([DateTime]::Now - $State.Ticker.Timestamp).TotalSeconds)
        $StatusText.Text = "只读现货行情 · $Age 秒前"
        $StatusText.ToolTip = $null
        $SourceDot.Fill = Get-Brush '#FF30D18B'
    }
    else {
        $StatusText.Text = '只读现货行情 · 无需 API Key'
        $StatusText.ToolTip = $null
        $SourceDot.Fill = Get-Brush '#FFFFB44A'
    }
}

function Update-Mascot {
    $Now = [DateTime]::UtcNow
    $DeltaSeconds = ($Now - $State.LastAnimation).TotalSeconds
    if ($DeltaSeconds -le 0 -or $DeltaSeconds -gt 0.25) {
        $DeltaSeconds = 0.016
    }
    $State.LastAnimation = $Now
    $State.Phase += $DeltaSeconds * 3.2
    $Mood = $State.Direction
    $Weights = New-Object 'double[]' $BullFrames.Count

    $CycleLength = $BullFrames.Count
    if ($Mood -eq 'flat' -or $Mood -eq 'error') {
        $Weights[5] = 1.0
    }
    else {
        $Sequence = @(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
        $FramesPerSecond = $(if ($Mood -eq 'up') { 7.0 } elseif ($Mood -eq 'down') { 4.5 } else { 7.0 })
        $State.WalkPosition = ($State.WalkPosition + $DeltaSeconds * $FramesPerSecond) % $Sequence.Count
        $Segment = [int][Math]::Floor($State.WalkPosition)
        # 新帧的轮廓差异较大，交叉淡入会形成半透明重影；每个时刻只显示一张完整帧。
        $Weights[$Sequence[$Segment]] = 1.0
    }

    for ($Index = 0; $Index -lt $BullFrames.Count; $Index++) {
        $Weight = [double]$Weights[$Index]
        $BullFrames[$Index].Opacity = $Weight
        $BullFrames[$Index].Visibility = $(if ($Weight -gt 0.005) { 'Visible' } else { 'Collapsed' })
    }

    $StrideAngle = $State.WalkPosition / $CycleLength * 2.0 * [Math]::PI
    if ($Mood -eq 'up') {
        $OffsetY = -[Math]::Abs([Math]::Sin($StrideAngle * 2.0)) * 7.0
        $OffsetX = [Math]::Sin($StrideAngle) * 1.8
    }
    elseif ($Mood -eq 'down') {
        $OffsetY = 3.0 + [Math]::Sin($StrideAngle * 2.0) * 1.0
        $OffsetX = [Math]::Sin($StrideAngle) * 0.7
    }
    elseif ($Mood -eq 'flat') {
        $OffsetY = [Math]::Sin($State.Phase * 0.45) * 0.8
        $OffsetX = 0.0
    }
    else {
        $OffsetY = -[Math]::Abs([Math]::Sin($StrideAngle * 2.0)) * 2.2
        $OffsetX = [Math]::Sin($StrideAngle) * 0.9
    }
    $BullTransform.Y = $OffsetY
    $BullTransform.X = $OffsetX
    $BullCanvas.Opacity = 1.0

    $ShowBullCall = $false
    $ShowMamaCall = $false
    if ($Mood -eq 'up') {
        if ($Now -ge $State.NextBullCall) {
            $State.BullCallUntil = $Now.AddSeconds(1.1)
            $State.NextBullCall = $Now.AddSeconds(2.8 + (Get-Random -Minimum 0 -Maximum 1900) / 1000.0)
            Play-EffectAudio $BullCallPlayer
        }
        $ShowBullCall = ($Now -lt $State.BullCallUntil)
    }
    else {
        $State.NextBullCall = [DateTime]::MinValue
        $State.BullCallUntil = [DateTime]::MinValue
    }

    if ($Mood -eq 'down') {
        if ($Now -ge $State.NextMamaCall) {
            $State.MamaCallUntil = $Now.AddSeconds(1.1)
            $State.NextMamaCall = $Now.AddSeconds(2.8 + (Get-Random -Minimum 0 -Maximum 1900) / 1000.0)
            Play-EffectAudio $MamaCallPlayer
        }
        $ShowMamaCall = ($Now -lt $State.MamaCallUntil)
    }
    else {
        $State.NextMamaCall = [DateTime]::MinValue
        $State.MamaCallUntil = [DateTime]::MinValue
    }

    $BullCallout.Visibility = $(if ($ShowBullCall) { 'Visible' } else { 'Collapsed' })
    if ($ShowBullCall) {
        $CallProgress = 1.0 - [Math]::Max(0.0, ($State.BullCallUntil - $Now).TotalSeconds) / 1.1
        $BullCallout.Opacity = [Math]::Min(1.0, [Math]::Min($CallProgress * 4.0, (1.0 - $CallProgress) * 4.0))
        $CalloutScale = 0.82 + [Math]::Min(0.18, $CallProgress * 0.36)
        $BullCalloutScale.ScaleX = $CalloutScale
        $BullCalloutScale.ScaleY = $CalloutScale
        $BubbleText.Text = '牛来！'
    }
    elseif ($Mood -eq 'up' -and $State.LastMood -eq 'up') {
        $BubbleText.Text = '上涨走起'
    }

    $MamaCallout.Visibility = $(if ($ShowMamaCall) { 'Visible' } else { 'Collapsed' })
    if ($ShowMamaCall) {
        $MamaProgress = 1.0 - [Math]::Max(0.0, ($State.MamaCallUntil - $Now).TotalSeconds) / 1.1
        $MamaCallout.Opacity = [Math]::Min(1.0, [Math]::Min($MamaProgress * 4.0, (1.0 - $MamaProgress) * 4.0))
        $MamaScale = 0.82 + [Math]::Min(0.18, $MamaProgress * 0.36)
        $MamaCalloutScale.ScaleX = $MamaScale
        $MamaCalloutScale.ScaleY = $MamaScale
        $BubbleText.Text = '妈妈'
    }
    elseif ($Mood -eq 'down' -and $State.LastMood -eq 'down') {
        $BubbleText.Text = '回调中…'
    }

    if ($State.LastMood -ne $Mood) {
        $Colors = Get-TrendColors
        $UpColor = $Colors[0]
        $DownColor = $Colors[1]
        $SleepZ.Visibility = $(if ($Mood -eq 'flat') { 'Visible' } else { 'Collapsed' })
        $ErrorMark.Visibility = $(if ($Mood -eq 'error') { 'Visible' } else { 'Collapsed' })

        switch ($Mood) {
            'up' {
                $BubbleText.Text = '上涨走起'
                $BubbleText.Foreground = Get-Brush $UpColor
                $BubbleBorder.BorderBrush = Get-Brush $UpColor
            }
            'down' {
                $BubbleText.Text = '回调中…'
                $BubbleText.Foreground = Get-Brush $DownColor
                $BubbleBorder.BorderBrush = Get-Brush $DownColor
            }
            'flat' {
                $BubbleText.Text = '横盘休息'
                $BubbleText.Foreground = Get-Brush '#FF83A8FF'
                $BubbleBorder.BorderBrush = Get-Brush '#FF83A8FF'
            }
            'error' {
                $BubbleText.Text = '行情走丢了'
                $BubbleText.Foreground = Get-Brush '#FFFF5F6D'
                $BubbleBorder.BorderBrush = Get-Brush '#FFFF5F6D'
            }
            default {
                $BubbleText.Text = '盯盘中'
                $BubbleText.Foreground = Get-Brush '#FFFFB44A'
                $BubbleBorder.BorderBrush = Get-Brush '#FFFFB44A'
            }
        }
        $State.LastMood = $Mood
    }

    # 状态刚切换时，特效文字优先于默认的趋势气泡。
    if ($ShowBullCall) {
        $BubbleText.Text = '牛来！'
    }
    elseif ($ShowMamaCall) {
        $BubbleText.Text = '妈妈'
    }
}

function Apply-WindowSize {
    $LogicalHeight = $(if ($State.Compact) { 116 } else { 340 })
    $ScaleRoot.RenderTransform = New-Object Windows.Media.ScaleTransform($State.Scale, $State.Scale)
    $Window.Width = 340 * $State.Scale
    $Window.Height = $LogicalHeight * $State.Scale
    $MascotRow.Height = New-Object Windows.GridLength($(if ($State.Compact) { 0 } else { 208 }))
    $MascotArea.Visibility = $(if ($State.Compact) { 'Collapsed' } else { 'Visible' })
}

function Center-Window {
    $Window.Left = [Math]::Max(0, ([System.Windows.SystemParameters]::WorkArea.Width - $Window.Width) / 2)
    $Window.Top = [Math]::Max(0, ([System.Windows.SystemParameters]::WorkArea.Height - $Window.Height) / 2)
}

function Reset-MarketState {
    $State.Ticker = $null
    $State.PreviousPrice = $null
    $State.Direction = 'idle'
    $State.Error = ''
    $State.Fetching = $false
    $State.FetchTask = $null
    $State.NextFetch = [DateTime]::MinValue
    Update-StaticUi
}

function New-DemoTicker {
    $State.DemoStep = [int]$State.DemoStep + 1
    $Step = [int]$State.DemoStep
    $Base = [double]$DemoBase[$State.Symbol]
    if ($State.Ticker -and $State.Ticker.Provider -eq '演示') {
        $Base = [double]$State.Ticker.Price
    }
    $Wave = [Math]::Sin($Step * 0.9) * 0.0009
    $Noise = [Math]::Sin($Step * 2.31) * 0.00028
    $Price = $Base * (1 + $Wave + $Noise)
    return [pscustomobject]@{
        Symbol    = $State.Symbol
        Price     = $Price
        ChangePct = 1.18 + [Math]::Sin($Step * 0.33) * 0.9
        Provider  = '演示'
        Timestamp = [DateTime]::Now
    }
}

function Apply-Ticker {
    param([pscustomobject]$Ticker)
    $State.PreviousPrice = [double]$Ticker.Price
    $State.Ticker = $Ticker
    # 每个币种都按其当前 24 小时涨跌幅判定，避免刷新间的报价噪声反复切换状态。
    $State.Direction = Get-MarketDirection ([double]$Ticker.ChangePct)
    $State.Error = ''
    $State.Fetching = $false
    $State.FetchTask = $null
    $State.NextFetch = [DateTime]::Now.AddSeconds($State.Interval)
    Update-StaticUi
}

function Start-ProviderFetch {
    param([string]$Provider)
    $Instrument = $State.Symbol.Replace('/', '')
    if ($Provider -eq 'Binance') {
        $Url = 'https://data-api.binance.vision/api/v3/ticker/24hr?symbol=' + [Uri]::EscapeDataString($Instrument)
    }
    else {
        $OkxInstrument = $State.Symbol.Replace('/', '-')
        $Url = 'https://www.okx.com/api/v5/market/ticker?instId=' + [Uri]::EscapeDataString($OkxInstrument)
    }
    $State.ActiveProvider = $Provider
    $State.Fetching = $true
    $State.FetchTask = $HttpClient.GetStringAsync($Url)
    Update-StaticUi
}

function Start-Fetch {
    if ($State.Paused -or $State.Fetching) {
        return
    }
    if ($State.Source -eq '演示') {
        Apply-Ticker (New-DemoTicker)
        return
    }
    $Provider = $(if ($State.Source -eq '自动') { 'Binance' } else { $State.Source })
    Start-ProviderFetch $Provider
}

function Complete-FetchIfReady {
    if (-not $State.Fetching -or $null -eq $State.FetchTask -or -not $State.FetchTask.IsCompleted) {
        return
    }
    try {
        $Json = $State.FetchTask.GetAwaiter().GetResult()
        if ($State.ActiveProvider -eq 'Binance') {
            $Ticker = ConvertFrom-BinanceTicker $Json $State.Symbol
        }
        else {
            $Ticker = ConvertFrom-OkxTicker $Json $State.Symbol
        }
        Apply-Ticker $Ticker
    }
    catch {
        if ($State.Source -eq '自动' -and $State.ActiveProvider -eq 'Binance') {
            Start-ProviderFetch 'OKX'
            return
        }
        $State.Error = $_.Exception.Message
        $State.Direction = 'error'
        $State.Fetching = $false
        $State.FetchTask = $null
        $State.NextFetch = [DateTime]::Now.AddSeconds($State.Interval)
        Update-StaticUi
    }
}

function New-MenuItem {
    param(
        [string]$Header,
        [object]$Tag,
        [switch]$Checkable
    )
    $Item = New-Object Windows.Controls.MenuItem
    $Item.Header = $Header
    $Item.Tag = $Tag
    $Item.IsCheckable = $Checkable
    return $Item
}

$MainMenu = New-Object Windows.Controls.ContextMenu
$MainMenu.FontFamily = 'Microsoft YaHei UI'
$MainMenu.FontSize = 13

$CoinMenu = New-MenuItem '币种' $null
foreach ($Symbol in $Symbols) {
    $Item = New-MenuItem $Symbol $Symbol -Checkable
    $Item.Add_Click({
        param($Sender)
        $State.Symbol = [string]$Sender.Tag
        Set-CheckedItems $CoinMenu.Items $State.Symbol
        Reset-MarketState
    })
    [void]$CoinMenu.Items.Add($Item)
}
[void]$MainMenu.Items.Add($CoinMenu)

$SourceMenu = New-MenuItem '行情源' $null
foreach ($Source in @('自动', 'Binance', 'OKX', '演示')) {
    $Item = New-MenuItem $Source $Source -Checkable
    $Item.Add_Click({
        param($Sender)
        $State.Source = [string]$Sender.Tag
        Set-CheckedItems $SourceMenu.Items $State.Source
        Reset-MarketState
    })
    [void]$SourceMenu.Items.Add($Item)
}
[void]$MainMenu.Items.Add($SourceMenu)

$IntervalMenu = New-MenuItem '刷新间隔' $null
foreach ($Seconds in @(2, 5, 10, 30)) {
    $Item = New-MenuItem "$Seconds 秒" $Seconds -Checkable
    $Item.Add_Click({
        param($Sender)
        $State.Interval = [int]$Sender.Tag
        Set-CheckedItems $IntervalMenu.Items $State.Interval
        $State.NextFetch = [DateTime]::MinValue
        Update-StaticUi
    })
    [void]$IntervalMenu.Items.Add($Item)
}
[void]$MainMenu.Items.Add($IntervalMenu)

$SizeMenu = New-MenuItem '大小' $null
foreach ($Entry in @(@('80%', 0.8), @('100%', 1.0), @('125%', 1.25))) {
    $Item = New-MenuItem $Entry[0] $Entry[1] -Checkable
    $Item.Add_Click({
        param($Sender)
        $State.Scale = [double]$Sender.Tag
        Set-CheckedItems $SizeMenu.Items $State.Scale
        Apply-WindowSize
    })
    [void]$SizeMenu.Items.Add($Item)
}
[void]$MainMenu.Items.Add($SizeMenu)
[void]$MainMenu.Items.Add((New-Object Windows.Controls.Separator))

$TopmostItem = New-MenuItem '窗口置顶' $null -Checkable
$TopmostItem.IsChecked = $true
$TopmostItem.Add_Click({ $Window.Topmost = $TopmostItem.IsChecked })
[void]$MainMenu.Items.Add($TopmostItem)

$SoundItem = New-MenuItem '声音提醒' $null -Checkable
$SoundItem.IsChecked = $State.Sound
$SoundItem.Add_Click({ $State.Sound = $SoundItem.IsChecked })
[void]$MainMenu.Items.Add($SoundItem)

$ColorItem = New-MenuItem '国内配色（红涨绿跌）' $null -Checkable
$ColorItem.IsChecked = $true
$ColorItem.Add_Click({
    $State.DomesticColors = $ColorItem.IsChecked
    $State.LastMood = ''
    Update-StaticUi
    Update-Mascot
})
[void]$MainMenu.Items.Add($ColorItem)

$PauseItem = New-MenuItem '暂停刷新' $null -Checkable
$PauseItem.Add_Click({
    $State.Paused = $PauseItem.IsChecked
    if (-not $State.Paused) {
        $State.NextFetch = [DateTime]::MinValue
    }
    Update-StaticUi
})
[void]$MainMenu.Items.Add($PauseItem)

$CompactItem = New-MenuItem '收起 / 展开' $null
$CompactItem.Add_Click({
    $State.Compact = -not $State.Compact
    Apply-WindowSize
})
[void]$MainMenu.Items.Add($CompactItem)

$CenterItem = New-MenuItem '移到屏幕中间' $null
$CenterItem.Add_Click({ Center-Window })
[void]$MainMenu.Items.Add($CenterItem)

[void]$MainMenu.Items.Add((New-Object Windows.Controls.Separator))
$AboutItem = New-MenuItem '关于币圈牛' $null
$AboutItem.Add_Click({
    $NewLine = [Environment]::NewLine
    $AboutText = '币圈牛 1.0' + $NewLine + $NewLine +
        '只读数字货币桌面悬浮行情。' + $NewLine +
        '公开数据源：Binance / OKX' + $NewLine +
        '不需要 API Key，不读取钱包，不执行交易。' + $NewLine + $NewLine +
        '拖动移动，右键设置，双击收起。' + $NewLine +
        '行情可能延迟，仅供信息展示，不构成投资建议。'
    [void][Windows.MessageBox]::Show(
        $AboutText,
        '关于币圈牛',
        [Windows.MessageBoxButton]::OK,
        [Windows.MessageBoxImage]::Information
    )
})
[void]$MainMenu.Items.Add($AboutItem)

$ExitItem = New-MenuItem '退出' $null
$ExitItem.Add_Click({ $Window.Close() })
[void]$MainMenu.Items.Add($ExitItem)

$Window.ContextMenu = $MainMenu
Set-CheckedItems $CoinMenu.Items $State.Symbol
Set-CheckedItems $SourceMenu.Items $State.Source
Set-CheckedItems $IntervalMenu.Items $State.Interval
Set-CheckedItems $SizeMenu.Items $State.Scale

$Window.Add_MouseLeftButtonDown({
    param($Sender, $Event)
    if ($Event.ClickCount -ge 2) {
        $State.Compact = -not $State.Compact
        Apply-WindowSize
        return
    }
    try {
        $Window.DragMove()
    }
    catch {
    }
})

$Window.Add_KeyDown({
    param($Sender, $Event)
    if ($Event.Key -eq [Windows.Input.Key]::Escape) {
        $State.Compact = -not $State.Compact
        Apply-WindowSize
    }
})

$Window.Add_Closed({
    $State.Closed = $true
    $BullCallPlayer.Close()
    $MamaCallPlayer.Close()
    if ($null -ne $HttpClient) {
        $HttpClient.Dispose()
    }
})

$Timer = New-Object Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(16)
$LastAgeUpdate = [DateTime]::MinValue
$Timer.Add_Tick({
    if ($State.Closed) {
        $Timer.Stop()
        return
    }
    Complete-FetchIfReady
    if (-not $State.Paused -and -not $State.Fetching -and [DateTime]::Now -ge $State.NextFetch) {
        Start-Fetch
    }
    Update-Mascot
    if (([DateTime]::Now - $LastAgeUpdate).TotalSeconds -ge 1) {
        $script:LastAgeUpdate = [DateTime]::Now
        Update-StaticUi
    }
})

Apply-WindowSize
Center-Window
Initialize-EffectAudio
Initialize-BullSprites
Update-StaticUi
Update-Mascot

if ($RenderPreview) {
    Apply-Ticker (New-DemoTicker)
    Apply-Ticker (New-DemoTicker)
    $State.WalkPosition = 3.0
    $State.LastAnimation = [DateTime]::UtcNow
    Update-Mascot
    $ScaleRoot.Measure([Windows.Size]::new(340, 340))
    $ScaleRoot.Arrange([Windows.Rect]::new(0, 0, 340, 340))
    $ScaleRoot.UpdateLayout()
    $Bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap(340, 340, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $Bitmap.Render($ScaleRoot)
    $Encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $Encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($Bitmap))
    $Stream = [IO.File]::Open($RenderPreview, [IO.FileMode]::Create)
    try {
        $Encoder.Save($Stream)
    }
    finally {
        $Stream.Dispose()
        $HttpClient.Dispose()
    }
    Write-Output 'PREVIEW_RENDER_OK'
    exit 0
}

$Timer.Start()

if ($SmokeTest) {
    $Window.Opacity = 0
    $CloseTimer = New-Object Windows.Threading.DispatcherTimer
    $CloseTimer.Interval = [TimeSpan]::FromMilliseconds(800)
    $CloseTimer.Add_Tick({
        $CloseTimer.Stop()
        $Window.Close()
    })
    $CloseTimer.Start()
}

[void]$Window.ShowDialog()

if ($SmokeTest) {
    Write-Output 'GUI_SMOKE_TEST_OK'
}
