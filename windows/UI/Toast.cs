using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Threading;

namespace ClaudeDisplay.UI;

/// <summary>Kleine Mitteilung unten rechts, verschwindet nach 8 Sekunden (oder per Klick).</summary>
public sealed class Toast : Window
{
    static readonly List<Toast> open = [];

    public static void Show(string title, string body)
    {
        Dispatcher.UIThread.Post(() =>
        {
            var t = new Toast(title, body);
            open.Add(t);
            t.Closed += (_, _) => { open.Remove(t); Arrange(); };
            t.Show();
            Arrange();
            DispatcherTimer.RunOnce(() => { if (t.IsVisible) t.Close(); }, TimeSpan.FromSeconds(8));
        });
    }

    /// <summary>Untereinander am unteren rechten Rand stapeln.</summary>
    static void Arrange()
    {
        double y = 0;
        foreach (var t in open)
        {
            var screen = t.Screens.Primary?.WorkingArea ?? new PixelRect(0, 0, 1280, 800);
            double scale = t.Screens.Primary?.Scaling ?? 1;
            int w = (int)(t.Width * scale), h = (int)((t.Height is double.NaN ? 92 : t.Height) * scale);
            t.Position = new PixelPoint(screen.Right - w - 16, screen.Bottom - h - 16 - (int)y);
            y += h + 10;
        }
    }

    Toast(string title, string body)
    {
        Width = 360; Height = 92;
        SystemDecorations = SystemDecorations.None;
        Topmost = true; ShowActivated = false; ShowInTaskbar = false; CanResize = false;
        Background = Brushes.Transparent;
        TransparencyLevelHint = [WindowTransparencyLevel.Transparent];
        var text = Look.Tx(body, 12.5, color: Look.Secondary); text.TextWrapping = TextWrapping.Wrap;
        Content = new Border
        {
            CornerRadius = new CornerRadius(14), Padding = new Thickness(16, 12),
            Background = Look.B(Look.T.Surface.Ui), BorderBrush = Look.AccentGradient, BorderThickness = new Thickness(1.2),
            Child = new StackPanel { Spacing = 4, Children = {
                new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { new AppMark(18), Look.Tx(title, 14, FontWeight.SemiBold) } },
                text } },
        };
        PointerPressed += (_, _) => Close();
    }
}
