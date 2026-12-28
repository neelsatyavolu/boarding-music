using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;

[assembly: AssemblyTitle("Boarding Music")]
[assembly: AssemblyProduct("Boarding Music")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Neel Satyavolu. MIT License.")]
[assembly: AssemblyVersion("2.0.0.0")]

namespace BoardingMusic {
 public partial class App {
  static readonly string[] Regions = { "All", "Europe", "Middle East and Africa", "Americas", "Asia Pacific" };
  readonly Library library; readonly Saved saved; readonly Window window;
  Shelf shelf, findingIn; Airline finding; string region = "All"; int searchId;

  T Get<T>(string name) where T : class { return window.FindName(name) as T; }

  [STAThread] public static int Main(string[] args) {
   string home = AppDomain.CurrentDomain.BaseDirectory;
   try {
    if (args.Length == 2) {
     if (args[0] == "--preview") { new App(new Library(home,home,null)).Preview(args[1]); return 0; }
     if (args[0] == "--test") return Tests.Run(home,args[1]);
     if (args[0] == "--check-library") return Tests.CheckLibrary(new Library(home,home,null),args[1]);
     if (args[0] == "--check-youtube") return Tests.CheckYouTube(home,args[1]);
    }
    var host = new Application(); var app = new App(new Library(home,home,null));
    host.DispatcherUnhandledException += (s,e) => { MessageBox.Show(e.Exception.Message,"Boarding Music",MessageBoxButton.OK,MessageBoxImage.Error); e.Handled = true; };
    host.Run(app.window); return 0;
   } catch (Exception e) {
    if (args.Length > 1) File.WriteAllText(args[1] + ".error.txt",e.ToString()); else MessageBox.Show(e.Message,"Boarding Music",MessageBoxButton.OK,MessageBoxImage.Error);
    return 1;
   }
  }

  internal App(Library library) {
   this.library = library; saved = library.LoadSettings(); shelf = library.Music;
   using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("Main.xaml")) window = (Window)XamlReader.Load(stream);
   SetUpPlayer();
   Get<RadioButton>("MusicTab").Checked += (s,e) => { CloseVideo(); Open(library.Music); };
   Get<RadioButton>("SafetyTab").Checked += (s,e) => Open(library.Safety);
   foreach (string name in Regions) {
    var tab = new RadioButton { Content = name, Style = (Style)window.FindResource("Tab"), GroupName = "Region", IsChecked = name == "All" };
    string chosen = name; tab.Checked += (s,e) => { region = chosen; if (ViewerOpen) CloseVideo(); Show(); }; Get<StackPanel>("Tabs").Children.Add(tab);
   }
   Get<TextBox>("Search").TextChanged += (s,e) => { if (ViewerOpen) CloseVideo(); Show(); };
   Get<ScrollViewer>("Scroll").SizeChanged += (s,e) => Columns(e.NewSize.Width);
   foreach (string list in new[] { "Ready", "Missing" }) Get<ItemsControl>(list).AddHandler(Button.ClickEvent,new RoutedEventHandler((s,e) => Pick(shelf,(Airline)((Button)e.OriginalSource).Tag)));
   Get<ItemsControl>("Packs").AddHandler(Button.ClickEvent,new RoutedEventHandler((s,e) => PlayPack(shelf,(Pack)((Button)e.OriginalSource).Tag)));
   Get<ItemsControl>("Results").AddHandler(Button.ClickEvent,new RoutedEventHandler((s,e) => Use((Found)((Button)e.OriginalSource).Tag)));
   Get<Button>("Play").Click += (s,e) => Toggle();
   Get<Button>("Previous").Click += (s,e) => Step(-1); Get<Button>("Next").Click += (s,e) => Step(1);
   Get<Button>("Fade").Click += (s,e) => FadeTo(0,FadeOutSeconds,Pause);
   Get<Button>("Change").Click += (s,e) => { if (current != null && current.Airline != null) { SetFullScreen(false); OpenFinder(current.Shelf,current.Airline); } };
   Get<Button>("CloseVideo").Click += (s,e) => CloseVideo(); Get<Button>("FullScreen").Click += (s,e) => SetFullScreen(true);
   Get<Grid>("Viewer").MouseLeftButtonDown += (s,e) => { if (e.ClickCount == 2) SetFullScreen(!fullScreen); };
   Point last = new Point(); window.MouseMove += (s,e) => { var now = e.GetPosition(window); if (fullScreen && now != last) ShowBar(true); last = now; };
   Get<Button>("FinderClose").Click += (s,e) => CloseFinder();
   Get<Button>("QueryGo").Click += (s,e) => Find();
   Get<TextBox>("Query").KeyDown += (s,e) => { if (e.Key == Key.Enter) Find(); };
   var volume = Get<Slider>("Volume"); volume.Value = saved.Volume; volume.ValueChanged += (s,e) => { saved.Volume = e.NewValue; ApplyVolume(); };
   Get<Slider>("Seek").ValueChanged += (s,e) => { if (!updatingSeek) player.Position = TimeSpan.FromSeconds(e.NewValue); };
   window.PreviewKeyDown += Keys;
   window.Closed += (s,e) => { player.Close(); library.SaveSettings(saved); };
   CueLast(); Show(); Refresh();
  }

  void Columns(double width) {
   int count = Math.Max(2,(int)((width - 26) / 208)); Get<ItemsControl>("Ready").Tag = count; Get<ItemsControl>("Missing").Tag = count;
   Get<ItemsControl>("Packs").Tag = shelf.Packs.Count == 4 && width < 1000 ? 2 : shelf.Packs.Count;
   Get<TextBlock>("VolumeLabel").Visibility = width < 1000 ? Visibility.Collapsed : Visibility.Visible;
  }
  void Open(Shelf chosen) { shelf = chosen; CloseFinder(); Show(); Columns(Get<ScrollViewer>("Scroll").ActualWidth); Get<ScrollViewer>("Scroll").ScrollToTop(); }

  void Show() {
   string words = Get<TextBox>("Search").Text.Trim(); Func<Airline,bool> exact = a => String.Equals(a.Code,words,StringComparison.OrdinalIgnoreCase);
   var match = shelf.Airlines.Where(a => (region == "All" || a.Region == region) && (exact(a) || a.Name.IndexOf(words,StringComparison.CurrentCultureIgnoreCase) >= 0)).OrderBy(a => exact(a) ? 0 : 1).ThenBy(a => a.Name,StringComparer.CurrentCultureIgnoreCase).ToList();
   var ready = match.Where(a => a.Track != null).ToList(); var missing = match.Where(a => a.Track == null).ToList();
   Get<ItemsControl>("Ready").ItemsSource = ready; Get<ItemsControl>("Missing").ItemsSource = missing; Get<ItemsControl>("Packs").ItemsSource = shelf.Packs;
   Get<StackPanel>("PackArea").Visibility = region == "All" && words == "" ? Visibility.Visible : Visibility.Collapsed;
   Get<TextBlock>("MissingTitle").Text = shelf.Video ? "No safety video yet. Click one to find it on YouTube." : "No music yet. Click one to find it on YouTube.";
   Get<TextBlock>("MissingTitle").Visibility = missing.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
   Get<TextBlock>("Empty").Visibility = match.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
  }

  void Keys(object sender, KeyEventArgs e) {
   bool typing = Keyboard.FocusedElement is TextBox; var search = Get<TextBox>("Search");
   if (e.Key == Key.F && Keyboard.Modifiers == ModifierKeys.Control) { SetFullScreen(false); search.Focus(); search.SelectAll(); e.Handled = true; }
   else if (e.Key == Key.F11) { SetFullScreen(!fullScreen); e.Handled = true; }
   else if (e.Key == Key.Space && !typing && (fullScreen || !(Keyboard.FocusedElement is Button))) { Toggle(); e.Handled = true; }
   else if (e.Key == Key.Escape) { if (fullScreen) SetFullScreen(false); else if (Get<Border>("Finder").Visibility == Visibility.Visible) CloseFinder(); else if (ViewerOpen) CloseVideo(); else search.Text = ""; e.Handled = true; }
   else if (e.Key == Key.Enter && Keyboard.FocusedElement == search) { var first = Get<ItemsControl>("Ready").Items.OfType<Airline>().Concat(Get<ItemsControl>("Missing").Items.OfType<Airline>()).FirstOrDefault(); if (first != null) Pick(shelf,first); e.Handled = true; }
  }

  // Finding another clip on YouTube
  void OpenFinder(Shelf target, Airline airline) {
   findingIn = target; finding = airline; Get<Border>("Finder").Visibility = Visibility.Visible; Get<TextBlock>("FinderTitle").Text = airline.Name;
   Get<TextBox>("Query").Text = airline.Name + (target.Video ? " safety video" : " boarding music"); Find();
  }
  void CloseFinder() { searchId++; finding = null; Get<Border>("Finder").Visibility = Visibility.Collapsed; }
  void Busy(bool on, bool known) { var bar = Get<ProgressBar>("FinderProgress"); bar.Visibility = on ? Visibility.Visible : Visibility.Collapsed; bar.IsIndeterminate = !known; bar.Value = 0; }

  async void Find() {
   string words = Get<TextBox>("Query").Text.Trim(); if (words == "") return;
   int id = ++searchId; var status = Get<TextBlock>("FinderStatus"); var results = Get<ItemsControl>("Results");
   results.ItemsSource = null; results.IsEnabled = true; status.Text = "Searching YouTube…"; Busy(true,false);
   try {
    var found = await library.YouTube.Search(words); if (id != searchId) return;
    results.ItemsSource = found; status.Text = found.Count == 0 ? "Nothing found. Try different words." : "Choose one to download and play.";
   } catch (Exception e) { if (id != searchId) return; status.Text = e.Message; }
   Busy(false,false);
  }
  async void Use(Found found) {
   var airline = finding; var target = findingIn; int id = ++searchId; var status = Get<TextBlock>("FinderStatus"); var results = Get<ItemsControl>("Results");
   results.IsEnabled = false; status.Text = "Downloading " + found.Title; Busy(true,true);
   try {
    var track = await target.Get(Track.For(found.Id,found.Title),p => window.Dispatcher.BeginInvoke(new Action(() => { if (id == searchId) Get<ProgressBar>("FinderProgress").Value = p; })));
    bool replacing = current != null && current.Airline == airline && pack == null; if (replacing) player.Close();
    target.Assign(airline,track); Show();
    // The panel may have moved on to another airline while this downloaded; only take over playback if it has not.
    if (id == searchId) CloseFinder(); else if (!replacing) return;
    LeavePack(); Load(new Cue { Shelf = target, Airline = airline, Name = airline.Name, Track = track });
   } catch (Exception e) { if (id != searchId) return; status.Text = e.Message; results.IsEnabled = true; Busy(false,false); }
  }
 }
}
