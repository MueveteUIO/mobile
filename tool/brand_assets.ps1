param([string]$Root)
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

public static class Brand {
  public static Color Bg;
  public static Rectangle Box;

  static Bitmap Load(string p) { using (var i = Image.FromFile(p)) return new Bitmap(i); }

  // Separates the mark from the flat background: alpha from the colour
  // distance to the background, colour "unmixed" so antialiased edges
  // composite cleanly on any surface. mono: white silhouette, red stop
  // centre punched out (Android 13 themed icon).
  public static Bitmap Mark(string src, bool mono) {
    var s = Load(src);
    int w = s.Width, h = s.Height;
    long br = 0, bgc = 0, bb = 0; int n = 0;
    foreach (var pt in new[] { new Point(20, 20), new Point(w - 20, 20), new Point(20, h - 20), new Point(w - 20, h - 20), new Point(w / 2, 60), new Point(w / 2, h - 60) }) {
      var c = s.GetPixel(pt.X, pt.Y); br += c.R; bgc += c.G; bb += c.B; n++;
    }
    Bg = Color.FromArgb((int)(br / n), (int)(bgc / n), (int)(bb / n));
    var o = new Bitmap(w, h, PixelFormat.Format32bppArgb);
    var rs = s.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
    var ro = o.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
    var a = new byte[w * h * 4]; Marshal.Copy(rs.Scan0, a, 0, a.Length);
    var b = new byte[a.Length];
    int minx = w, miny = h, maxx = 0, maxy = 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
      int i = (y * w + x) * 4;
      double B = a[i], G = a[i + 1], R = a[i + 2];
      double d = Math.Sqrt((R - Bg.R) * (R - Bg.R) + (G - Bg.G) * (G - Bg.G) + (B - Bg.B) * (B - Bg.B));
      double al = Math.Max(0, Math.Min(1, (d - 30) / 70.0));
      if (al <= 0) continue;
      double r = Clamp((R - (1 - al) * Bg.R) / al), g = Clamp((G - (1 - al) * Bg.G) / al), bl = Clamp((B - (1 - al) * Bg.B) / al);
      if (mono) {
        bool red = r > 140 && g < 90 && bl < 90;
        if (red) continue;
        r = g = bl = 255;
      }
      b[i] = (byte)bl; b[i + 1] = (byte)g; b[i + 2] = (byte)r; b[i + 3] = (byte)(al * 255);
      if (al > 0.5) { if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y; }
    }
    Marshal.Copy(b, 0, ro.Scan0, b.Length);
    s.UnlockBits(rs); o.UnlockBits(ro); s.Dispose();
    if (!mono) Box = Rectangle.FromLTRB(minx, miny, maxx + 1, maxy + 1);
    return o;
  }

  static double Clamp(double v) { return v < 0 ? 0 : (v > 255 ? 255 : v); }

  // Draws the mark centred, `frac` of the canvas width.
  public static void Place(Bitmap mark, int size, double frac, bool fill, bool opaque, string path) {
    Canvas(mark, size, size, frac, fill, opaque, path);
  }

  public static void Canvas(Bitmap mark, int cw, int ch, double frac, bool fill, bool opaque, string path) {
    var c = new Bitmap(cw, ch, opaque ? PixelFormat.Format24bppRgb : PixelFormat.Format32bppArgb);
    using (var g = Graphics.FromImage(c)) {
      g.Clear(fill || opaque ? Bg : Color.Transparent);
      g.InterpolationMode = InterpolationMode.HighQualityBicubic;
      g.PixelOffsetMode = PixelOffsetMode.HighQuality;
      g.SmoothingMode = SmoothingMode.HighQuality;
      g.CompositingQuality = CompositingQuality.HighQuality;
      double sc = frac * cw / Box.Width;
      double dw = Box.Width * sc, dh = Box.Height * sc;
      var dest = new RectangleF((float)((cw - dw) / 2), (float)((ch - dh) / 2), (float)dw, (float)dh);
      using (var ia = new ImageAttributes()) {
        ia.SetWrapMode(WrapMode.TileFlipXY);
        g.DrawImage(mark, Rectangle.Round(dest), Box.X, Box.Y, Box.Width, Box.Height, GraphicsUnit.Pixel, ia);
      }
    }
    c.Save(path, ImageFormat.Png); c.Dispose();
  }

  public static void Jpeg(string src, string dst, int width, long quality) {
    using (var s = Image.FromFile(src)) {
      int h = (int)Math.Round((double)s.Height * width / s.Width);
      using (var c = new Bitmap(width, h, PixelFormat.Format24bppRgb)) {
        using (var g = Graphics.FromImage(c)) {
          g.InterpolationMode = InterpolationMode.HighQualityBicubic;
          g.PixelOffsetMode = PixelOffsetMode.HighQuality;
          using (var ia = new ImageAttributes()) {
            ia.SetWrapMode(WrapMode.TileFlipXY);
            g.DrawImage(s, new Rectangle(0, 0, width, h), 0, 0, s.Width, s.Height, GraphicsUnit.Pixel, ia);
          }
        }
        var enc = Array.Find(ImageCodecInfo.GetImageEncoders(), e => e.MimeType == "image/jpeg");
        var ps = new EncoderParameters(1);
        ps.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, quality);
        c.Save(dst, enc, ps);
      }
    }
  }
}
'@

$src = Join-Path $Root 'docs\brand\source'
$res = Join-Path $Root 'android\app\src\main\res'
$color = [Brand]::Mark((Join-Path $src 'icon_chatgpt.png'), $false)
$mono = [Brand]::Mark((Join-Path $src 'icon_chatgpt.png'), $true)
$hex = '#{0:X2}{1:X2}{2:X2}' -f [Brand]::Bg.R, [Brand]::Bg.G, [Brand]::Bg.B
"bg $hex box $([Brand]::Box)"

# Android: legacy square icons + adaptive layers (108 dp canvas, mark inside the 66 dp safe circle).
$dens = @{ 'mdpi' = 1.0; 'hdpi' = 1.5; 'xhdpi' = 2.0; 'xxhdpi' = 3.0; 'xxxhdpi' = 4.0 }
foreach ($k in $dens.Keys) {
  $f = $dens[$k]
  $mip = Join-Path $res "mipmap-$k"; $dr = Join-Path $res "drawable-$k"
  New-Item -ItemType Directory -Force $mip, $dr | Out-Null
  [Brand]::Place($color, [int](48 * $f), 0.74, $true, $true, (Join-Path $mip 'ic_launcher.png'))
  [Brand]::Place($color, [int](108 * $f), 0.58, $false, $false, (Join-Path $dr 'ic_launcher_foreground.png'))
  [Brand]::Place($mono, [int](108 * $f), 0.58, $false, $false, (Join-Path $dr 'ic_launcher_monochrome.png'))
  [Brand]::Canvas($color, [int](200 * $f), [int](120 * $f), 0.9, $false, $false, (Join-Path $dr 'splash_mark.png'))
}

# iOS: opaque, full-bleed (the system rounds it).
$ios = Join-Path $Root 'ios\Runner\Assets.xcassets\AppIcon.appiconset'
$json = Get-Content (Join-Path $ios 'Contents.json') -Raw | ConvertFrom-Json
$done = @{}
foreach ($i in $json.images) {
  if ($done.ContainsKey($i.filename)) { continue }
  $px = [int][Math]::Round([double]($i.size.Split('x')[0]) * [double]($i.scale.TrimEnd('x')))
  [Brand]::Place($color, $px, 0.74, $true, $true, (Join-Path $ios $i.filename))
  $done[$i.filename] = $px
}
"ios $($done.Count) icons"

# In-app brand mark (transparent) and store/master icon.
$img = Join-Path $Root 'assets\images'
New-Item -ItemType Directory -Force $img | Out-Null
[Brand]::Canvas($color, 720, 320, 0.94, $false, $false, (Join-Path $img 'brand_mark.png'))
[Brand]::Place($color, 512, 0.74, $true, $true, (Join-Path $Root 'docs\brand\icon_play_store_512.png'))
[Brand]::Place($color, 1024, 0.74, $true, $true, (Join-Path $Root 'docs\brand\icon_master_1024.png'))

# Onboarding illustrations: 1440 px wide JPEG.
[Brand]::Jpeg((Join-Path $src 'onboarding_1_ruta_gemini.jpg'), (Join-Path $img 'onboarding_ruta.jpg'), 1440, 84)
[Brand]::Jpeg((Join-Path $src 'onboarding_2_avisos_gemini.jpg'), (Join-Path $img 'onboarding_avisos.jpg'), 1440, 84)
[Brand]::Jpeg((Join-Path $src 'onboarding_3_lugares_gemini.jpg'), (Join-Path $img 'onboarding_lugares.jpg'), 1440, 84)
Get-ChildItem $img | ForEach-Object { "$($_.Name) $([int]($_.Length/1024)) KB" }
