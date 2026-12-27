using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

[assembly: AssemblyTitle("Boarding Music")]
[assembly: AssemblyVersion("1.0.0.0")]

namespace BoardingMusic {
 public class App {
  const double FadeOutSeconds = 8, SwitchSeconds = 0.5, TickSeconds = 0.05;
  static readonly string[] Regions = { "All", "Europe", "Middle East and Africa", "Americas", "Asia Pacific" };
  readonly Library library; readonly Saved saved; readonly Window window;
  readonly MediaPlayer player = new MediaPlayer();
  readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(TickSeconds) };
  Airline current, finding; bool playing, updatingSeek; string region = "All";
  double level = 1, fadeStep; Action afterFade; int searchId;

  T Get<T>(string name) where T : class { return window.FindName(name) as T; }

  [STAThread] public static int Main(string[] args) {
   try {
    var app = new App(AppDomain.CurrentDomain.BaseDirectory);
    if (args.Length == 2 && args[0] == "--preview") { app.Preview(args[1]); return 0; }
    if (args.Length == 2 && args[0] == "--ui-test") return app.UiTest(args[1]);
    if (args.Length == 2 && args[0] == "--self-test") return new SelfTest(app.library).Run(args[1]);
    var host = new Application();
    host.DispatcherUnhandledException += (s,e) => { MessageBox.Show(e.Exception.Message,"Boarding Music",MessageBoxButton.OK,MessageBoxImage.Error); e.Handled = true; };
    host.Run(app.window); return 0;
   } catch (Exception e) {
    if (args.Length > 1) File.WriteAllText(args[1] + ".error.txt",e.ToString()); else MessageBox.Show(e.Message,"Boarding Music",MessageBoxButton.OK,MessageBoxImage.Error);
    return 1;
   }
  }

  App(string root) {
   library = new Library(root); saved = library.LoadSettings();
   using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Main.xaml")) window = (Window)XamlReader.Load(stream);
   foreach (string name in Regions) {
    var tab = new RadioButton { Content = name, Style = (Style)window.FindResource("Tab"), GroupName = "Region", IsChecked = name == "All" };
    string chosen = name; tab.Checked += (s,e) => { region = chosen; Show(); }; Get<StackPanel>("Tabs").Children.Add(tab);
   }
   Get<TextBox>("Search").TextChanged += (s,e) => Show();
   Get<ScrollViewer>("Scroll").SizeChanged += (s,e) => Columns(e.NewSize.Width);
   foreach (string list in new[] { "Ready", "Missing" }) Get<ItemsControl>(list).AddHandler(Button.ClickEvent,new RoutedEventHandler((s,e) => Pick((Airline)((Button)e.OriginalSource).Tag)));
   Get<ItemsControl>("Results").AddHandler(Button.ClickEvent,new RoutedEventHandler((s,e) => Use((Found)((Button)e.OriginalSource).Tag)));
   Get<Button>("Play").Click += (s,e) => Toggle();
   Get<Button>("Fade").Click += (s,e) => FadeTo(0,FadeOutSeconds,Pause);
   Get<Button>("Change").Click += (s,e) => { if (current != null) OpenFinder(current); };
   Get<Button>("FinderClose").Click += (s,e) => CloseFinder();
   Get<Button>("QueryGo").Click += (s,e) => Find();
   Get<TextBox>("Query").KeyDown += (s,e) => { if (e.Key == Key.Enter) Find(); };
   var volume = Get<Slider>("Volume"); volume.Value = saved.Volume; volume.ValueChanged += (s,e) => { saved.Volume = e.NewValue; ApplyVolume(); };
   Get<Slider>("Seek").ValueChanged += (s,e) => { if (!updatingSeek) player.Position = TimeSpan.FromSeconds(e.NewValue); };
   player.MediaEnded += (s,e) => { player.Position = TimeSpan.Zero; player.Play(); };
   player.MediaFailed += (s,e) => { string name = current == null ? "" : current.Name; Pause(); MessageBox.Show(window,"Windows could not play the " + name + " track. Use Change track to pick another.\n\n" + e.ErrorException.Message,"Boarding Music"); };
   timer.Tick += (s,e) => Tick();
   window.PreviewKeyDown += Keys;
   window.Closed += (s,e) => { player.Close(); library.SaveSettings(saved); };
   current = library.Airlines.FirstOrDefault(a => a.Code == saved.Last && a.Track != null);
   if (current != null) player.Open(new Uri(library.PathOf(current.Track)));
   Show(); Refresh();
  }

  void Columns(double width) { int count = Math.Max(2,(int)((width - 26) / 208)); Get<ItemsControl>("Ready").Tag = count; Get<ItemsControl>("Missing").Tag = count; }

  void Show() {
   string words = Get<TextBox>("Search").Text.Trim();
   var match = library.Airlines.Where(a => (region == "All" || a.Region == region) && (a.Name.IndexOf(words,StringComparison.CurrentCultureIgnoreCase) >= 0 || String.Equals(a.Code,words,StringComparison.OrdinalIgnoreCase))).OrderBy(a => String.Equals(a.Code,words,StringComparison.OrdinalIgnoreCase) ? 0 : 1).ThenBy(a => a.Name,StringComparer.CurrentCultureIgnoreCase).ToList();
   var ready = match.Where(a => a.Track != null).ToList(); var missing = match.Where(a => a.Track == null).ToList();
   Get<ItemsControl>("Ready").ItemsSource = ready; Get<ItemsControl>("Missing").ItemsSource = missing;
   Get<TextBlock>("MissingTitle").Visibility = missing.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
   Get<TextBlock>("Empty").Visibility = match.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
  }

  void Keys(object sender, KeyEventArgs e) {
   bool typing = Keyboard.FocusedElement is TextBox;
   if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control) { Get<TextBox>("Search").Focus(); Get<TextBox>("Search").SelectAll(); e.Handled = true; }
   else if (e.Key == Key.Space && !typing && !(Keyboard.FocusedElement is Button)) { Toggle(); e.Handled = true; }
   else if (e.Key == Key.Escape) { if (Get<Border>("Finder").Visibility == Visibility.Visible) CloseFinder(); else Get<TextBox>("Search").Text = ""; e.Handled = true; }
   else if (e.Key == Key.Enter && Keyboard.FocusedElement == Get<TextBox>("Search")) { var first = Get<ItemsControl>("Ready").Items.OfType<Airline>().Concat(Get<ItemsControl>("Missing").Items.OfType<Airline>()).FirstOrDefault(); if (first != null) Pick(first); e.Handled = true; }
  }

  // Playback
  void Pick(Airline airline) {
   if (airline.Track == null) { OpenFinder(airline); return; }
   if (airline == current) { Toggle(); return; }
   if (playing) FadeTo(0,SwitchSeconds,() => Start(airline)); else Start(airline);
  }
  void Start(Airline airline) {
   if (current != null) current.SetState(false,false);
   current = airline; saved.Last = airline.Code; library.SaveSettings(saved);
   player.Open(new Uri(library.PathOf(airline.Track))); Resume();
  }
  void Resume() { afterFade = null; fadeStep = 0; level = 1; ApplyVolume(); player.Play(); playing = true; timer.Start(); Refresh(); }
  void Pause() { player.Pause(); playing = false; timer.Stop(); Refresh(); }
  void Toggle() { if (current == null) return; if (playing && fadeStep == 0) Pause(); else Resume(); }
  void FadeTo(double target, double seconds, Action then) { fadeStep = (target - level) * TickSeconds / seconds; afterFade = then; Refresh(); }
  void ApplyVolume() { player.Volume = saved.Volume * saved.Volume * level; }

  void Tick() {
   if (fadeStep != 0) {
    level = Math.Max(0,level + fadeStep); ApplyVolume();
    if (level <= 0) { var then = afterFade; fadeStep = 0; afterFade = null; if (then != null) then(); return; }
   }
   ShowPosition();
  }
  void ShowPosition() {
   if (!player.NaturalDuration.HasTimeSpan) { Get<TextBlock>("Time").Text = ""; return; }
   double total = player.NaturalDuration.TimeSpan.TotalSeconds; var seek = Get<Slider>("Seek");
   updatingSeek = true; seek.Maximum = total; seek.Value = player.Position.TotalSeconds; updatingSeek = false;
   Get<TextBlock>("Time").Text = Library.Clock(player.Position.TotalSeconds) + " / " + Library.Clock(total);
  }
  void Refresh() {
   bool has = current != null, fading = fadeStep != 0;
   if (has) current.SetState(true,playing);
   Get<Button>("Play").Content = playing && !fading ? "Pause" : "Play";
   foreach (string name in new[] { "Play", "Change" }) Get<Button>(name).IsEnabled = has;
   Get<Button>("Fade").IsEnabled = playing && !fading; Get<Button>("Fade").Content = fading ? "Fading…" : "Fade out"; Get<Slider>("Seek").IsEnabled = has;
   Get<Run>("NowName").Text = has ? current.Name : "Pick an airline"; Get<Run>("NowTrack").Text = has ? current.Track.Title : "Its boarding music loops until you stop it.";
  }

  // Finding music on YouTube
  void OpenFinder(Airline airline) {
   finding = airline; Get<Border>("Finder").Visibility = Visibility.Visible; Get<TextBlock>("FinderTitle").Text = airline.Name;
   Get<TextBox>("Query").Text = airline.Name + " boarding music"; Find();
  }
  void CloseFinder() { searchId++; finding = null; Get<Border>("Finder").Visibility = Visibility.Collapsed; }
  void Busy(bool on, bool known) { var bar = Get<ProgressBar>("FinderProgress"); bar.Visibility = on ? Visibility.Visible : Visibility.Collapsed; bar.IsIndeterminate = !known; bar.Value = 0; }

  async void Find() {
   string words = Get<TextBox>("Query").Text.Trim(); if (words == "") return;
   int id = ++searchId; var status = Get<TextBlock>("FinderStatus"); var results = Get<ItemsControl>("Results");
   results.ItemsSource = null; results.IsEnabled = true; status.Text = "Searching YouTube…"; Busy(true,false);
   try {
    var found = await library.Search(words); if (id != searchId) return;
    results.ItemsSource = found; status.Text = found.Count == 0 ? "Nothing found. Try different words." : "Choose one to download and play.";
   } catch (Exception e) { if (id != searchId) return; status.Text = e.Message; }
   Busy(false,false);
  }
  async void Use(Found found) {
   var airline = finding; int id = ++searchId; var status = Get<TextBlock>("FinderStatus"); var results = Get<ItemsControl>("Results");
   results.IsEnabled = false; status.Text = "Downloading " + found.Title; Busy(true,true);
   try {
    var track = await library.Download(airline,found,p => window.Dispatcher.BeginInvoke(new Action(() => { if (id == searchId) Get<ProgressBar>("FinderProgress").Value = p; })));
    bool replacing = airline == current; if (replacing) { player.Close(); }
    library.Assign(airline,track); Show();
    // The panel may have moved on to another airline while this downloaded; only take over playback if it has not.
    if (id == searchId) { CloseFinder(); Start(airline); } else if (replacing) Start(airline);
   } catch (Exception e) { if (id != searchId) return; status.Text = e.Message; results.IsEnabled = true; Busy(false,false); }
  }

  // Drives the real controls in a window placed off-screen, muted and without taking focus.
  int UiTest(string output) {
   var lines = new List<string>(); int bad = 0;
   Action<bool,string> check = (ok,what) => { if (!ok) bad++; lines.Add((ok ? "ok   " : "FAIL ") + what); };
   Action<string> click = name => Get<Button>(name).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
   Action<string> tile = code => { var list = library.Airlines.First(a => a.Code == code).Track != null ? "Ready" : "Missing"; var box = new List<Button>(); Collect(Get<ItemsControl>(list),box); box.First(b => ((Airline)b.Tag).Code == code).RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); };
   double volume = saved.Volume; string last = saved.Last; System.Threading.SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
   window.WindowStartupLocation = WindowStartupLocation.Manual; window.Left = -6000; window.Top = 0; window.ShowActivated = false; window.ShowInTaskbar = false; window.Show();
   try {
    Get<Slider>("Volume").Value = 0;
    tile("LH"); SelfTest.Wait(() => player.Position.TotalSeconds > 0.2,6); check(playing && current.Code == "LH" && player.Position.TotalSeconds > 0,"clicking a logo plays it");
    tile("QF"); SelfTest.Wait(() => current.Code == "QF" && player.Position.TotalSeconds > 0.2,6); check(playing && current.Code == "QF","clicking another airline switches to it");
    check(library.Airlines.Count(a => a.Active) == 1,"only one airline is marked active");
    Get<Slider>("Seek").Value = 60; SelfTest.Wait(() => player.Position.TotalSeconds > 60,4); check(player.Position.TotalSeconds >= 60,"the position slider seeks");
    player.Position = player.NaturalDuration.TimeSpan - TimeSpan.FromSeconds(1); SelfTest.Wait(() => player.Position.TotalSeconds < 30,6); SelfTest.Wait(() => player.Position.TotalSeconds > 0.2 && player.Position.TotalSeconds < 30,3); check(playing && player.Position.TotalSeconds < 30 && player.Position.TotalSeconds > 0,"the track loops at the end");
    click("Play"); check(!playing,"pause"); click("Play"); check(playing,"resume");
    click("Fade"); SelfTest.Wait(() => !playing,14); check(!playing && level <= 0,"fade out ends paused"); click("Play"); check(playing && level == 1,"play after a fade is back at full level"); click("Play");
    Get<TextBox>("Search").Text = "BA"; check(((Airline)Get<ItemsControl>("Ready").Items[0]).Code == "BA","searching BA lists British Airways first"); Get<TextBox>("Search").Text = "";
    SelfTest.Wait(() => false,0.3); tile("IB"); SelfTest.Wait(() => Get<ItemsControl>("Results").Items.Count > 0,20); check(Get<ItemsControl>("Results").Items.Count > 0,"an airline without music opens YouTube results");
   } catch (Exception e) { check(false,e.ToString()); }
   saved.Last = last; saved.Volume = volume; player.Close(); library.SaveSettings(saved);
   lines.Insert(0,bad == 0 ? "PASS" : "FAIL"); File.WriteAllLines(output,lines); return bad;
  }
  static void Collect(DependencyObject root, List<Button> into) { for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++) { var child = VisualTreeHelper.GetChild(root,i); if (child is Button) into.Add((Button)child); else Collect(child,into); } }

  // Off-screen pictures for checking the layout without opening a window.
  void Preview(string folder) {
   Directory.CreateDirectory(folder);
   Shot(folder,"start",1240,780);
   current = library.Airlines.First(a => a.Code == "BA"); playing = true; Refresh();
   Shot(folder,"playing",1240,780); Shot(folder,"narrow",820,560); Shot(folder,"wide",2560,1400);
   Get<ScrollViewer>("Scroll").ScrollToEnd(); Shot(folder,"end",1240,780); Get<ScrollViewer>("Scroll").ScrollToTop();
   Get<Border>("Finder").Visibility = Visibility.Visible; Get<TextBlock>("FinderTitle").Text = "Iberia"; Get<TextBox>("Query").Text = "Iberia boarding music"; Get<TextBlock>("FinderStatus").Text = "Choose one to download and play.";
   Get<ItemsControl>("Results").ItemsSource = Enumerable.Range(1,6).Select(i => new Found { Title = "Sample result " + i + " with a title that is long enough to wrap", Info = "4:0" + i + "   Channel" }).ToList();
   Shot(folder,"finder",1240,780); Get<Border>("Finder").Visibility = Visibility.Collapsed; Get<TextBox>("Search").Text = "brit"; Shot(folder,"search",1240,780);
  }
  void Shot(string folder, string name, int width, int height) {
   var content = (FrameworkElement)window.Content;
   for (int pass = 0; pass < 3; pass++) { content.Measure(new Size(width,height)); content.Arrange(new Rect(0,0,width,height)); content.UpdateLayout(); window.Dispatcher.Invoke(DispatcherPriority.Background,new Action(() => { })); }
   var visual = new DrawingVisual(); using (var context = visual.RenderOpen()) { context.DrawRectangle(window.Background,null,new Rect(0,0,width,height)); context.DrawRectangle(new VisualBrush(content),null,new Rect(0,0,width,height)); }
   var bitmap = new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32); bitmap.Render(visual);
   var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap)); using (var stream = File.Create(Path.Combine(folder,name + ".png"))) encoder.Save(stream);
  }
 }

 /// <summary>Silently opens every track, then does one real YouTube search and download into a scratch folder.</summary>
 class SelfTest {
  readonly Library library; public SelfTest(Library library) { this.library = library; }
  public static void Wait(Func<bool> done, double seconds) { var end = DateTime.Now.AddSeconds(seconds); while (!done() && DateTime.Now < end) { Dispatcher.CurrentDispatcher.Invoke(DispatcherPriority.Background,new Action(() => { })); System.Threading.Thread.Sleep(10); } }
  static string Probe(string path) {
   var player = new MediaPlayer { Volume = 0 }; string error = null; bool opened = false;
   player.MediaOpened += (s,e) => opened = true; player.MediaFailed += (s,e) => error = e.ErrorException.Message;
   player.Open(new Uri(path)); player.Play(); Wait(() => error != null || (opened && player.Position.TotalSeconds > 0.05),8);
   string result = error ?? (opened && player.NaturalDuration.HasTimeSpan && player.Position.TotalSeconds > 0 ? "ok " + Library.Clock(player.NaturalDuration.TimeSpan.TotalSeconds) : "did not start");
   if (result.StartsWith("ok") ) { player.Position = TimeSpan.FromSeconds(player.NaturalDuration.TimeSpan.TotalSeconds / 2); double from = player.NaturalDuration.TimeSpan.TotalSeconds / 2; Wait(() => player.Position.TotalSeconds > from + 0.05,5); if (player.Position.TotalSeconds < from) result = "cannot seek"; }
   player.Close(); return result;
  }
  public int Run(string output) {
   var lines = new List<string>(); int bad = 0;
   foreach (var airline in library.Airlines) {
    if (airline.Logo == null) { bad++; lines.Add(airline.Code + " logo missing"); }
    if (airline.Track == null) continue;
    string result = Probe(library.PathOf(airline.Track)); if (!result.StartsWith("ok")) bad++; lines.Add(airline.Code + " " + result);
   }
   try {
    var found = library.Search("Wizz Air boarding music").Result; lines.Add("search returned " + found.Count);
    double last = 0; var track = library.Download(new Airline { Code = "TEST" },found.First(),p => last = p).Result;
    string result = Probe(library.PathOf(track)); if (!result.StartsWith("ok")) bad++; lines.Add("download " + last + "% then " + result); File.Delete(library.PathOf(track));
   } catch (Exception e) { bad++; lines.Add("youtube FAILED " + e.GetBaseException().Message); }
   lines.Insert(0,bad == 0 ? "PASS" : "FAIL " + bad); File.WriteAllLines(output,lines); return bad;
  }
 }
}
