# cs2-dot - красная точка-оверлей, позиция задаётся в процентах от экрана.
# Запуск: start.cmd  (или powershell -ExecutionPolicy Bypass -File cs2-dot.ps1)

param([switch]$Check)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Definition

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$src = @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

namespace Cs2Dot
{
    [StructLayout(LayoutKind.Sequential, Pack = 1)]
    public struct BLENDFUNCTION
    {
        public byte BlendOp;
        public byte BlendFlags;
        public byte SourceConstantAlpha;
        public byte AlphaFormat;
    }

    public static class Native
    {
        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
        [DllImport("user32.dll")]
        public static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")]
        public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")]
        public static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")]
        public static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")]
        public static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);
        [DllImport("gdi32.dll")]
        public static extern bool DeleteObject(IntPtr hObject);
        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref Point pptDst, ref Size psize,
            IntPtr hdcSrc, ref Point pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")]
        public static extern IntPtr SetProcessDpiAwarenessContext(IntPtr value);
        [DllImport("user32.dll")]
        public static extern uint GetDpiForSystem();
        [DllImport("user32.dll")]
        public static extern bool DestroyIcon(IntPtr hIcon);
        [DllImport("user32.dll")]
        public static extern IntPtr SetWinEventHook(uint eventMin, uint eventMax, IntPtr hmodWinEventProc,
            WinEventDelegate lpfnWinEventProc, uint idProcess, uint idThread, uint dwFlags);
        [DllImport("user32.dll")]
        public static extern bool UnhookWinEvent(IntPtr hWinEventHook);

        public delegate void WinEventDelegate(IntPtr hook, uint evt, IntPtr hwnd,
            int idObject, int idChild, uint thread, uint time);

        public const uint EVENT_SYSTEM_FOREGROUND = 0x0003;
        public const uint WINEVENT_OUTOFCONTEXT = 0x0000;
        public const uint WINEVENT_SKIPOWNPROCESS = 0x0002;

        public const int WS_EX_LAYERED = 0x00080000;
        public const int WS_EX_TRANSPARENT = 0x00000020;
        public const int WS_EX_TOOLWINDOW = 0x00000080;
        public const int WS_EX_NOACTIVATE = 0x08000000;

        public static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
        public const uint SWP_NOSIZE = 0x0001;
        public const uint SWP_NOMOVE = 0x0002;
        public const uint SWP_NOACTIVATE = 0x0010;

        public const int WM_HOTKEY = 0x0312;
        public const uint MOD_ALT = 0x0001;
        public const uint MOD_CONTROL = 0x0002;
        public const uint MOD_SHIFT = 0x0004;
        public const uint MOD_NOREPEAT = 0x4000;

        public static readonly IntPtr DPI_PER_MONITOR_V2 = new IntPtr(-4);
    }

    public class Config
    {
        public double XPercent;
        public double YPercent;
        public int Shape;
        public int DotSize;
        public int Length;
        public int Gap;
        public int Thickness;
        public int Opacity;
        public bool Outline;
        public bool Visible;
        public int Monitor;
        public Color Color;

        public Config()
        {
            XPercent = 50.0;
            YPercent = 50.0;
            Shape = 0;
            DotSize = 6;
            Length = 8;
            Gap = 4;
            Thickness = 2;
            Opacity = 100;
            Outline = true;
            Visible = true;
            Monitor = PrimaryIndex();
            Color = Color.Red;
        }

        public void Clamp()
        {
            if (XPercent < 0) XPercent = 0;
            if (XPercent > 100) XPercent = 100;
            if (YPercent < 0) YPercent = 0;
            if (YPercent > 100) YPercent = 100;
            if (Shape < 0 || Shape > 3) Shape = 0;
            if (DotSize < 1) DotSize = 1;
            if (DotSize > 200) DotSize = 200;
            if (Length < 1) Length = 1;
            if (Length > 400) Length = 400;
            if (Gap < 0) Gap = 0;
            if (Gap > 200) Gap = 200;
            if (Thickness < 1) Thickness = 1;
            if (Thickness > 20) Thickness = 20;
            if (Opacity < 5) Opacity = 5;
            if (Opacity > 100) Opacity = 100;
            if (Monitor < 0 || Monitor >= Screen.AllScreens.Length) Monitor = PrimaryIndex();
        }

        public static int PrimaryIndex()
        {
            Screen[] all = Screen.AllScreens;
            for (int i = 0; i < all.Length; i++) if (all[i].Primary) return i;
            return 0;
        }

        private static double D(string v) { return double.Parse(v, CultureInfo.InvariantCulture); }
        private static int I(string v) { return int.Parse(v, CultureInfo.InvariantCulture); }
        private static bool B(string v) { return v == "1" || v.ToLowerInvariant() == "true"; }

        public static Config Load(string path)
        {
            Config c = new Config();
            if (!File.Exists(path)) return c;
            string[] lines;
            try { lines = File.ReadAllLines(path); }
            catch { return c; }
            foreach (string raw in lines)
            {
                string line = raw.Trim();
                if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(";")) continue;
                int eq = line.IndexOf('=');
                if (eq <= 0) continue;
                string k = line.Substring(0, eq).Trim().ToLowerInvariant();
                string v = line.Substring(eq + 1).Trim();
                try
                {
                    switch (k)
                    {
                        case "x": c.XPercent = D(v); break;
                        case "y": c.YPercent = D(v); break;
                        case "shape": c.Shape = I(v); break;
                        case "dotsize": c.DotSize = I(v); break;
                        case "length": c.Length = I(v); break;
                        case "gap": c.Gap = I(v); break;
                        case "thickness": c.Thickness = I(v); break;
                        case "opacity": c.Opacity = I(v); break;
                        case "outline": c.Outline = B(v); break;
                        case "visible": c.Visible = B(v); break;
                        case "monitor": c.Monitor = I(v); break;
                        case "color": c.Color = ColorTranslator.FromHtml(v); break;
                    }
                }
                catch { }
            }
            c.Clamp();
            return c;
        }

        public void Save(string path)
        {
            StringBuilder sb = new StringBuilder();
            sb.AppendLine("# cs2-dot config");
            sb.AppendLine("x = " + XPercent.ToString("0.##", CultureInfo.InvariantCulture));
            sb.AppendLine("y = " + YPercent.ToString("0.##", CultureInfo.InvariantCulture));
            sb.AppendLine("shape = " + Shape);
            sb.AppendLine("dotsize = " + DotSize);
            sb.AppendLine("length = " + Length);
            sb.AppendLine("gap = " + Gap);
            sb.AppendLine("thickness = " + Thickness);
            sb.AppendLine("opacity = " + Opacity);
            sb.AppendLine("outline = " + (Outline ? "1" : "0"));
            sb.AppendLine("visible = " + (Visible ? "1" : "0"));
            sb.AppendLine("monitor = " + Monitor);
            sb.AppendLine("color = " + ColorTranslator.ToHtml(Color));
            try { File.WriteAllText(path, sb.ToString(), new UTF8Encoding(false)); }
            catch { }
        }
    }

    public static class Painter
    {
        public static Bitmap Render(Config c, out int half)
        {
            bool hasDot = (c.Shape == 0 || c.Shape == 3);
            bool hasRing = (c.Shape == 1);
            bool hasCross = (c.Shape == 2 || c.Shape == 3);

            int h = 3;
            if (hasDot) h = Math.Max(h, c.DotSize / 2 + 3);
            if (hasRing) h = Math.Max(h, c.DotSize / 2 + c.Thickness + 3);
            if (hasCross) h = Math.Max(h, c.Gap + c.Length + c.Thickness + 3);
            half = h;
            int size = h * 2 + 1;

            Bitmap bmp = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                float cx = h + 0.5f;
                float cy = h + 0.5f;
                Color edge = Color.FromArgb(210, 0, 0, 0);

                if (hasCross)
                {
                    g.SmoothingMode = SmoothingMode.None;
                    int t = c.Thickness;
                    int x0 = h - (t / 2);
                    int y0 = h - (t / 2);
                    Rectangle[] arms = new Rectangle[4];
                    arms[0] = new Rectangle(x0, h - c.Gap - c.Length, t, c.Length);
                    arms[1] = new Rectangle(x0, h + c.Gap + 1, t, c.Length);
                    arms[2] = new Rectangle(h - c.Gap - c.Length, y0, c.Length, t);
                    arms[3] = new Rectangle(h + c.Gap + 1, y0, c.Length, t);

                    if (c.Outline)
                    {
                        using (SolidBrush ob = new SolidBrush(edge))
                        {
                            foreach (Rectangle r in arms) g.FillRectangle(ob, Rectangle.Inflate(r, 1, 1));
                        }
                    }
                    using (SolidBrush mb = new SolidBrush(c.Color))
                    {
                        foreach (Rectangle r in arms) g.FillRectangle(mb, r);
                    }
                }

                // PixelOffsetMode.Half + координата (h + 0.5) => фигура центрируется
                // ровно на целевом пикселе; без этого GDI+ смещает её на полпикселя.
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.Half;

                if (hasDot)
                {
                    float d = c.DotSize;
                    if (c.Outline)
                    {
                        using (SolidBrush ob = new SolidBrush(edge))
                            g.FillEllipse(ob, cx - d / 2f - 1f, cy - d / 2f - 1f, d + 2f, d + 2f);
                    }
                    using (SolidBrush mb = new SolidBrush(c.Color))
                        g.FillEllipse(mb, cx - d / 2f, cy - d / 2f, d, d);
                }

                if (hasRing)
                {
                    float d = c.DotSize;
                    if (c.Outline)
                    {
                        using (Pen op = new Pen(edge, c.Thickness + 2f))
                            g.DrawEllipse(op, cx - d / 2f, cy - d / 2f, d, d);
                    }
                    using (Pen mp = new Pen(c.Color, c.Thickness))
                        g.DrawEllipse(mp, cx - d / 2f, cy - d / 2f, d, d);
                }
            }
            return bmp;
        }
    }

    public class OverlayForm : Form
    {
        private Bitmap current;
        private Point targetPixel;
        public Point TargetPixel { get { return targetPixel; } }

        public OverlayForm()
        {
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            TopMost = true;
            Text = "cs2-dot overlay";
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= Native.WS_EX_LAYERED | Native.WS_EX_TRANSPARENT
                            | Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE;
                return cp;
            }
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        public static Rectangle MonitorBounds(int index)
        {
            Screen[] all = Screen.AllScreens;
            if (index < 0 || index >= all.Length) index = 0;
            return all[index].Bounds;
        }

        public void ApplyConfig(Config c)
        {
            int half;
            Bitmap bmp = Painter.Render(c, out half);

            Rectangle b = MonitorBounds(c.Monitor);
            int px = b.Left + (int)Math.Round(b.Width * c.XPercent / 100.0);
            int py = b.Top + (int)Math.Round(b.Height * c.YPercent / 100.0);
            targetPixel = new Point(px, py);

            if (!c.Visible)
            {
                if (Visible) Hide();
                bmp.Dispose();
                return;
            }

            Bounds = new Rectangle(px - half, py - half, bmp.Width, bmp.Height);
            if (!Visible) Show();

            SetBitmap(bmp, (byte)Math.Round(255.0 * c.Opacity / 100.0));

            if (current != null) current.Dispose();
            current = bmp;

            ForceTopMost();
        }

        public void ForceTopMost()
        {
            if (!Visible || !IsHandleCreated) return;
            Native.SetWindowPos(Handle, Native.HWND_TOPMOST, 0, 0, 0, 0,
                Native.SWP_NOMOVE | Native.SWP_NOSIZE | Native.SWP_NOACTIVATE);
        }

        private void SetBitmap(Bitmap bitmap, byte alpha)
        {
            IntPtr screenDc = Native.GetDC(IntPtr.Zero);
            IntPtr memDc = Native.CreateCompatibleDC(screenDc);
            IntPtr hBitmap = IntPtr.Zero;
            IntPtr oldBitmap = IntPtr.Zero;
            try
            {
                hBitmap = bitmap.GetHbitmap(Color.FromArgb(0));
                oldBitmap = Native.SelectObject(memDc, hBitmap);

                Size sz = new Size(bitmap.Width, bitmap.Height);
                Point src = new Point(0, 0);
                Point dst = new Point(Left, Top);

                BLENDFUNCTION blend = new BLENDFUNCTION();
                blend.BlendOp = 0;
                blend.BlendFlags = 0;
                blend.SourceConstantAlpha = alpha;
                blend.AlphaFormat = 1;

                Native.UpdateLayeredWindow(Handle, screenDc, ref dst, ref sz, memDc, ref src, 0, ref blend, 2);
            }
            finally
            {
                Native.ReleaseDC(IntPtr.Zero, screenDc);
                if (hBitmap != IntPtr.Zero)
                {
                    Native.SelectObject(memDc, oldBitmap);
                    Native.DeleteObject(hBitmap);
                }
                Native.DeleteDC(memDc);
            }
        }
    }

    public class SettingsForm : Form
    {
        private const int HK_TOGGLE = 1;
        private const int HK_PANEL = 2;

        private readonly Config cfg;
        private readonly string cfgPath;
        private readonly OverlayForm overlay;
        private bool loading = true;
        private bool reallyExit = false;

        private ComboBox cbMonitor, cbShape;
        private NumericUpDown nX, nY, nDot, nLen, nGap, nThick, nOpacity;
        private Button btnColor;
        private CheckBox chkOutline, chkVisible;
        private Label lblPixels, lblHotkeys;
        private Timer topTimer, saveTimer;
        private NotifyIcon tray;
        private IntPtr trayIconHandle = IntPtr.Zero;
        private IntPtr winEventHook = IntPtr.Zero;
        private Native.WinEventDelegate winEventProc;
        private int reassertBurst = 0;

        public SettingsForm(Config config, string path, OverlayForm ov)
        {
            cfg = config;
            cfgPath = path;
            overlay = ov;

            float s = App.Scale;
            Font = new Font("Segoe UI", 9f * s);
            Text = "cs2-dot";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = true;
            StartPosition = FormStartPosition.CenterScreen;
            AutoSize = true;
            AutoSizeMode = AutoSizeMode.GrowAndShrink;
            ShowInTaskbar = true;

            TableLayoutPanel t = new TableLayoutPanel();
            t.ColumnCount = 2;
            t.AutoSize = true;
            t.AutoSizeMode = AutoSizeMode.GrowAndShrink;
            t.GrowStyle = TableLayoutPanelGrowStyle.AddRows;
            t.Dock = DockStyle.Fill;
            t.Padding = new Padding((int)(12 * s));
            Controls.Add(t);

            int w = (int)(160 * s);

            cbMonitor = new ComboBox();
            cbMonitor.DropDownStyle = ComboBoxStyle.DropDownList;
            cbMonitor.Width = w;
            FillMonitors();
            cbMonitor.SelectedIndexChanged += OnChanged;
            AddRow(t, "Монитор", cbMonitor);

            nX = MakeNum(w, 0, 100, 2, 0.10m);
            AddRow(t, "X, % от ширины", nX);

            nY = MakeNum(w, 0, 100, 2, 0.10m);
            AddRow(t, "Y, % от высоты", nY);

            lblPixels = new Label();
            lblPixels.AutoSize = true;
            lblPixels.ForeColor = SystemColors.GrayText;
            AddRow(t, "", lblPixels);

            cbShape = new ComboBox();
            cbShape.DropDownStyle = ComboBoxStyle.DropDownList;
            cbShape.Width = w;
            cbShape.Items.AddRange(new object[] { "Точка", "Кольцо", "Крест", "Точка + крест" });
            cbShape.SelectedIndexChanged += OnChanged;
            AddRow(t, "Форма", cbShape);

            nDot = MakeNum(w, 1, 200, 0, 1m);
            AddRow(t, "Диаметр точки, px", nDot);

            nLen = MakeNum(w, 1, 400, 0, 1m);
            AddRow(t, "Длина штриха, px", nLen);

            nGap = MakeNum(w, 0, 200, 0, 1m);
            AddRow(t, "Зазор от центра, px", nGap);

            nThick = MakeNum(w, 1, 20, 0, 1m);
            AddRow(t, "Толщина линии, px", nThick);

            nOpacity = MakeNum(w, 5, 100, 0, 5m);
            AddRow(t, "Непрозрачность, %", nOpacity);

            btnColor = new Button();
            btnColor.Width = w;
            btnColor.Height = (int)(26 * s);
            btnColor.FlatStyle = FlatStyle.Flat;
            btnColor.Text = "";
            btnColor.Click += OnPickColor;
            AddRow(t, "Цвет", btnColor);

            chkOutline = new CheckBox();
            chkOutline.Text = "Чёрная обводка";
            chkOutline.AutoSize = true;
            chkOutline.CheckedChanged += OnChanged;
            AddRow(t, "", chkOutline);

            chkVisible = new CheckBox();
            chkVisible.Text = "Показывать точку";
            chkVisible.AutoSize = true;
            chkVisible.CheckedChanged += OnChanged;
            AddRow(t, "", chkVisible);

            lblHotkeys = new Label();
            lblHotkeys.AutoSize = true;
            lblHotkeys.ForeColor = SystemColors.GrayText;
            lblHotkeys.Text = "Ctrl+Alt+H — показать / скрыть\r\nCtrl+Alt+P — открыть это окно";
            AddRow(t, "", lblHotkeys);

            FlowLayoutPanel buttons = new FlowLayoutPanel();
            buttons.AutoSize = true;
            buttons.AutoSizeMode = AutoSizeMode.GrowAndShrink;
            buttons.FlowDirection = FlowDirection.LeftToRight;
            buttons.Margin = new Padding(0, (int)(10 * s), 0, 0);

            Button bTray = new Button();
            bTray.Text = "Свернуть в трей";
            bTray.AutoSize = true;
            bTray.Click += delegate { Hide(); };
            buttons.Controls.Add(bTray);

            Button bReset = new Button();
            bReset.Text = "Сброс";
            bReset.AutoSize = true;
            bReset.Click += OnReset;
            buttons.Controls.Add(bReset);

            Button bExit = new Button();
            bExit.Text = "Выход";
            bExit.AutoSize = true;
            bExit.Click += delegate { reallyExit = true; Close(); };
            buttons.Controls.Add(bExit);

            t.Controls.Add(buttons);
            t.SetColumnSpan(buttons, 2);

            // Игра в полноэкранном оконном режиме поднимает своё окно в topmost-полосу,
            // перекрывая точку. Возвращаем её наверх по таймеру и дополнительной
            // серией повторов сразу после каждой смены активного окна.
            topTimer = new Timer();
            topTimer.Interval = 250;
            topTimer.Tick += delegate
            {
                overlay.ForceTopMost();
                if (reassertBurst > 0) reassertBurst--;
            };
            topTimer.Start();

            saveTimer = new Timer();
            saveTimer.Interval = 700;
            saveTimer.Tick += delegate { saveTimer.Stop(); cfg.Save(cfgPath); };

            BuildTray();
            LoadUi();
            loading = false;
            Apply();
        }

        private static NumericUpDown MakeNum(int width, decimal min, decimal max, int decimals, decimal step)
        {
            NumericUpDown n = new NumericUpDown();
            n.Width = width;
            n.Minimum = min;
            n.Maximum = max;
            n.DecimalPlaces = decimals;
            n.Increment = step;
            return n;
        }

        private void AddRow(TableLayoutPanel t, string caption, Control ctrl)
        {
            Label l = new Label();
            l.Text = caption;
            l.AutoSize = true;
            l.Anchor = AnchorStyles.Left;
            l.Margin = new Padding(3, (int)(7 * App.Scale), 8, 3);
            t.Controls.Add(l);
            ctrl.Anchor = AnchorStyles.Left;
            ctrl.Margin = new Padding(3, (int)(4 * App.Scale), 3, (int)(4 * App.Scale));
            t.Controls.Add(ctrl);
        }

        private void FillMonitors()
        {
            cbMonitor.Items.Clear();
            Screen[] all = Screen.AllScreens;
            for (int i = 0; i < all.Length; i++)
            {
                Rectangle b = all[i].Bounds;
                string name = "Монитор " + (i + 1) + " — " + b.Width + "x" + b.Height + (all[i].Primary ? " (основной)" : "");
                cbMonitor.Items.Add(name);
            }
            if (cbMonitor.Items.Count == 0) cbMonitor.Items.Add("Монитор 1");
        }

        private void BuildTray()
        {
            Bitmap b = new Bitmap(16, 16, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(b))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(Color.Transparent);
                g.FillEllipse(Brushes.Red, 3, 3, 10, 10);
            }
            trayIconHandle = b.GetHicon();
            b.Dispose();

            ContextMenuStrip menu = new ContextMenuStrip();
            ToolStripMenuItem miShow = new ToolStripMenuItem("Настройки");
            miShow.Click += delegate { ShowPanel(); };
            ToolStripMenuItem miToggle = new ToolStripMenuItem("Показать / скрыть точку");
            miToggle.Click += delegate { chkVisible.Checked = !chkVisible.Checked; };
            ToolStripMenuItem miExit = new ToolStripMenuItem("Выход");
            miExit.Click += delegate { reallyExit = true; Close(); };
            menu.Items.Add(miShow);
            menu.Items.Add(miToggle);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(miExit);

            tray = new NotifyIcon();
            tray.Icon = Icon.FromHandle(trayIconHandle);
            tray.Text = "cs2-dot";
            tray.Visible = true;
            tray.ContextMenuStrip = menu;
            tray.DoubleClick += delegate { ShowPanel(); };
        }

        private void ShowPanel()
        {
            Show();
            WindowState = FormWindowState.Normal;
            Activate();
        }

        private void LoadUi()
        {
            cfg.Clamp();
            cbMonitor.SelectedIndex = Math.Min(cfg.Monitor, cbMonitor.Items.Count - 1);
            nX.Value = (decimal)cfg.XPercent;
            nY.Value = (decimal)cfg.YPercent;
            cbShape.SelectedIndex = cfg.Shape;
            nDot.Value = cfg.DotSize;
            nLen.Value = cfg.Length;
            nGap.Value = cfg.Gap;
            nThick.Value = cfg.Thickness;
            nOpacity.Value = cfg.Opacity;
            chkOutline.Checked = cfg.Outline;
            chkVisible.Checked = cfg.Visible;
            btnColor.BackColor = cfg.Color;

            nX.ValueChanged += OnChanged;
            nY.ValueChanged += OnChanged;
            nDot.ValueChanged += OnChanged;
            nLen.ValueChanged += OnChanged;
            nGap.ValueChanged += OnChanged;
            nThick.ValueChanged += OnChanged;
            nOpacity.ValueChanged += OnChanged;
        }

        private void OnChanged(object sender, EventArgs e) { Apply(); }

        private void OnPickColor(object sender, EventArgs e)
        {
            ColorDialog d = new ColorDialog();
            d.FullOpen = true;
            d.Color = cfg.Color;
            if (d.ShowDialog(this) == DialogResult.OK)
            {
                cfg.Color = d.Color;
                btnColor.BackColor = d.Color;
                Apply();
            }
            d.Dispose();
        }

        private void OnReset(object sender, EventArgs e)
        {
            Config def = new Config();
            loading = true;
            cbMonitor.SelectedIndex = Math.Min(def.Monitor, cbMonitor.Items.Count - 1);
            nX.Value = (decimal)def.XPercent;
            nY.Value = (decimal)def.YPercent;
            cbShape.SelectedIndex = def.Shape;
            nDot.Value = def.DotSize;
            nLen.Value = def.Length;
            nGap.Value = def.Gap;
            nThick.Value = def.Thickness;
            nOpacity.Value = def.Opacity;
            chkOutline.Checked = def.Outline;
            chkVisible.Checked = def.Visible;
            cfg.Color = def.Color;
            btnColor.BackColor = def.Color;
            loading = false;
            Apply();
        }

        private void Apply()
        {
            if (loading) return;

            cfg.Monitor = Math.Max(0, cbMonitor.SelectedIndex);
            cfg.XPercent = (double)nX.Value;
            cfg.YPercent = (double)nY.Value;
            cfg.Shape = Math.Max(0, cbShape.SelectedIndex);
            cfg.DotSize = (int)nDot.Value;
            cfg.Length = (int)nLen.Value;
            cfg.Gap = (int)nGap.Value;
            cfg.Thickness = (int)nThick.Value;
            cfg.Opacity = (int)nOpacity.Value;
            cfg.Outline = chkOutline.Checked;
            cfg.Visible = chkVisible.Checked;
            cfg.Clamp();

            bool dot = (cfg.Shape == 0 || cfg.Shape == 1 || cfg.Shape == 3);
            bool cross = (cfg.Shape == 2 || cfg.Shape == 3);
            nDot.Enabled = dot;
            nLen.Enabled = cross;
            nGap.Enabled = cross;
            nThick.Enabled = (cfg.Shape != 0);

            overlay.ApplyConfig(cfg);

            Rectangle b = OverlayForm.MonitorBounds(cfg.Monitor);
            lblPixels.Text = "= пиксель " + overlay.TargetPixel.X + " x " + overlay.TargetPixel.Y
                           + "   (экран " + b.Width + "x" + b.Height + ")";

            saveTimer.Stop();
            saveTimer.Start();
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            Native.RegisterHotKey(Handle, HK_TOGGLE, Native.MOD_CONTROL | Native.MOD_ALT | Native.MOD_NOREPEAT, 0x48);
            Native.RegisterHotKey(Handle, HK_PANEL, Native.MOD_CONTROL | Native.MOD_ALT | Native.MOD_NOREPEAT, 0x50);

            winEventProc = new Native.WinEventDelegate(OnForegroundChanged);
            winEventHook = Native.SetWinEventHook(Native.EVENT_SYSTEM_FOREGROUND, Native.EVENT_SYSTEM_FOREGROUND,
                IntPtr.Zero, winEventProc, 0, 0, Native.WINEVENT_OUTOFCONTEXT | Native.WINEVENT_SKIPOWNPROCESS);
        }

        private void OnForegroundChanged(IntPtr hook, uint evt, IntPtr hwnd,
            int idObject, int idChild, uint thread, uint time)
        {
            reassertBurst = 12;
            overlay.ForceTopMost();
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == Native.WM_HOTKEY)
            {
                int id = m.WParam.ToInt32();
                if (id == HK_TOGGLE) chkVisible.Checked = !chkVisible.Checked;
                else if (id == HK_PANEL) ShowPanel();
            }
            base.WndProc(ref m);
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!reallyExit && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                Hide();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override void OnFormClosed(FormClosedEventArgs e)
        {
            cfg.Save(cfgPath);
            if (winEventHook != IntPtr.Zero) { try { Native.UnhookWinEvent(winEventHook); } catch { } }
            try { Native.UnregisterHotKey(Handle, HK_TOGGLE); } catch { }
            try { Native.UnregisterHotKey(Handle, HK_PANEL); } catch { }
            if (topTimer != null) topTimer.Stop();
            if (saveTimer != null) saveTimer.Stop();
            if (tray != null) { tray.Visible = false; tray.Dispose(); }
            if (trayIconHandle != IntPtr.Zero) Native.DestroyIcon(trayIconHandle);
            try { overlay.Close(); } catch { }
            base.OnFormClosed(e);
        }
    }

    public static class App
    {
        public static float Scale = 1f;

        public static void Run(string dir)
        {
            try { Native.SetProcessDpiAwarenessContext(Native.DPI_PER_MONITOR_V2); }
            catch { try { Native.SetProcessDPIAware(); } catch { } }
            try { uint d = Native.GetDpiForSystem(); if (d >= 96) Scale = d / 96f; }
            catch { }

            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            string path = Path.Combine(dir, "config.ini");
            Config cfg = Config.Load(path);
            OverlayForm ov = new OverlayForm();
            SettingsForm sf = new SettingsForm(cfg, path, ov);
            Application.Run(sf);
        }
    }
}
'@

Add-Type -TypeDefinition $src -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing'

if ($Check) { Write-Host 'compile OK'; exit 0 }

[Cs2Dot.App]::Run($root)
