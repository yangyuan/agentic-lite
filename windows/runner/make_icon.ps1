# Windows resource compiler requires ICO. Render only into the build directory
# from the six SVG paths, using Windows' own path parser and bitmap encoder.
param(
    [Parameter(Mandatory)][string] $Source,
    [Parameter(Mandatory)][string] $OutputFile
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, WindowsBase
[xml] $svg = Get-Content -LiteralPath $Source -Raw -Encoding UTF8
$mark = $svg.SelectSingleNode("//*[@id='mark']")
$paths = $mark.SelectNodes(".//*[local-name()='path']")
if ($paths.Count -ne 6) { throw 'Expected the six Agentic Lite bird paths.' }
$ink = [Windows.Media.BrushConverter]::new().ConvertFromString($mark.GetAttribute('stroke'))
$viewBox = $svg.DocumentElement.GetAttribute('viewBox').Split(' ') -as [double[]]

function New-AgenticIconFrame([int] $Size) {
    $visual = [Windows.Media.DrawingVisual]::new()
    $context = $visual.RenderOpen()
    try {
        # A light backing keeps the dark strokes visible on either taskbar.
        $paper = [Windows.Media.Brushes]::White
        $rect = [Windows.Rect]::new(0, 0, $Size, $Size)
        $context.DrawRoundedRectangle($paper, $null, $rect, $Size / 5, $Size / 5)
        $scale = $Size * 0.84 / $viewBox[2]
        $x = $Size * 0.08 - $viewBox[0] * $scale
        $y = $Size * 0.08 - $viewBox[1] * $scale
        $context.PushTransform([Windows.Media.MatrixTransform]::new($scale, 0, 0, $scale, $x, $y))
        $width = [Math]::Max([double]$mark.GetAttribute('stroke-width'), 1.1 / $scale)
        $pen = [Windows.Media.Pen]::new($ink, $width)
        $pen.LineJoin = $pen.StartLineCap = $pen.EndLineCap = 'Round'
        foreach ($path in $paths) {
            $data = $path.GetAttribute('d')
            # The three closed contours hide the rear wing. The folds are open.
            $fill = if ($data.EndsWith('Z')) { $paper } else { $null }
            $context.DrawGeometry($fill, $pen, [Windows.Media.Geometry]::Parse($data))
        }
        $context.Pop()
    } finally {
        $context.Close()
    }

    $image = [Windows.Media.Imaging.RenderTargetBitmap]::new(
        $Size, $Size, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $image.Render($visual)
    $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $memory = [IO.MemoryStream]::new()
    try {
        $encoder.Save($memory)
        return ,$memory.ToArray()
    } finally {
        $memory.Dispose()
    }
}

# ICONDIR, then one ICONDIRENTRY per resolution followed by its frame data.
$sizes = @(16, 20, 24, 32, 40, 48, 64, 128, 256)
$frames = foreach ($size in $sizes) { New-AgenticIconFrame $size }
$writer = [IO.BinaryWriter]::new([IO.File]::Create($OutputFile))
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $dimension = [byte]($sizes[$i] % 256)
        $writer.Write($dimension)
        $writer.Write($dimension)
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$frames[$i].Length)
        $writer.Write([uint32]$offset)
        $offset += $frames[$i].Length
    }
    foreach ($frame in $frames) { $writer.Write([byte[]]$frame) }
} finally {
    $writer.Dispose()
}
