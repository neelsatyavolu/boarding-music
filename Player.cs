using System;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Threading;

namespace BoardingMusic {
 /// <summary>Something to play: an airline's own track, or one item of a pack.</summary>
 class Cue { public Shelf Shelf; public Airline Airline; public string Name; public Track Track; }

 // Playback: one player for music and video, packs, fades and full screen.
 public partial class App {
  const double FadeOutSeconds = 8, PackFadeSeconds = 3, SwitchSeconds = 0.5, TickSeconds = 0.05;
  double packSeconds = 300;                                                       // a pack moves on after five minutes of one track
  readonly MediaPlayer player = new MediaPlayer(); readonly VideoDrawing picture = new VideoDrawing();
  readonly DispatcherTimer timer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(TickSeconds) }, hideBar = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2.5) };
  Cue current; Pack pack; int place, failures, request; bool playing, updatingSeek, fullScreen; string problem; WindowState stateBefore;
  double level = 1, fadeStep; Action afterFade;

  void SetUpPlayer() {
   picture.Player = player; Get<Image>("Picture").Source = new DrawingImage(picture);
   player.MediaOpened += (s,e) => { if (player.HasVideo) picture.Rect = new Rect(0,0,player.NaturalVideoWidth,player.NaturalVideoHeight); };
   player.MediaEnded += (s,e) => Ended();
   player.MediaFailed += (s,e) => { if (current != null) Failed("Windows could not play " + current.Name + ". " + e.ErrorException.Message); };
   timer.Tick += (s,e) => Tick(); hideBar.Tick += (s,e) => ShowBar(false);
  }

  void Pick(Shelf shelf, Airline airline) {
   if (airline.Track == null) { OpenFinder(shelf,airline); return; }
   if (current != null && airline == current.Airline && pack == null) { Toggle(); return; }
   LeavePack(); Load(new Cue { Shelf = shelf, Airline = airline, Name = airline.Name, Track = airline.Track });
  }
  void PlayPack(Shelf shelf, Pack chosen) {
   if (chosen == pack) { Toggle(); return; }
   LeavePack(); pack = chosen; pack.SetActive(true); place = 0; failures = 0; Load(FromPack(shelf,place));
  }
  Cue FromPack(Shelf shelf, int index) { var item = pack.Items[index]; return new Cue { Shelf = shelf, Airline = shelf.Find(item.Code), Name = item.Name, Track = shelf.Resolve(item.Id,item.Title) }; }
  void LeavePack() { if (pack != null) pack.SetActive(false); pack = null; }
  Shelf PackShelf { get { return library.Safety.Packs.Contains(pack) ? library.Safety : library.Music; } }
  void Step(int by) { if (pack == null) return; place = (place + by + pack.Items.Count) % pack.Items.Count; Load(FromPack(PackShelf,place)); }

  /// <summary>Downloads the cue if needed, then switches to it. Whatever is playing carries on until it is ready.</summary>
  async void Load(Cue next) {
   int id = ++request; problem = null; string error = null; bool waiting = next.Track.File == null;
   if (waiting) { Loading(next,"Downloading"); if (!playing) Say(next.Name,"Downloading. This happens once."); }
   try {
    next.Track = await next.Shelf.Get(next.Track,percent => window.Dispatcher.BeginInvoke(new Action(() => { if (waiting) Loading(next,((int)percent) + "%"); })));
   } catch (Exception e) { error = e.Message; }
   waiting = false; Loading(next,null); if (id != request) return;
   if (error != null) { Failed(next.Name + ": " + error); return; }
   if (playing) FadeTo(0,SwitchSeconds,() => Start(next)); else Start(next);
  }
  static void Loading(Cue cue, string text) { if (cue.Airline != null) cue.Airline.SetLoading(text); }

  void Failed(string message) {
   if (pack != null && ++failures < pack.Items.Count) { Step(1); return; }
   LeavePack(); if (playing) Pause(); problem = message; Refresh();
  }
  void Start(Cue next) {
   if (current != null && current.Airline != null) current.Airline.SetState(false,false);
   current = next; if (!next.Shelf.Video) { saved.Last = next.Airline.Code; library.SaveSettings(saved); }
   ShowViewer(next.Shelf.Video); player.Open(new Uri(next.Shelf.PathOf(next.Track))); Resume(); Prepare();
  }
  // Fetches the pack's next clip early so there is no gap. A failure here is reported when its turn comes.
  void Prepare() { if (pack == null) return; var next = FromPack(PackShelf,(place + 1) % pack.Items.Count); next.Shelf.Get(next.Track,p => { }).ContinueWith(t => t.Exception,TaskContinuationOptions.OnlyOnFaulted); }

  void Resume() { afterFade = null; fadeStep = 0; level = 1; problem = null; ApplyVolume(); player.Play(); playing = true; timer.Start(); Refresh(); }
  void Pause() { player.Pause(); playing = false; fadeStep = 0; timer.Stop(); Refresh(); }
  void Toggle() { if (current == null) return; if (playing && fadeStep == 0) Pause(); else Resume(); }
  void FadeTo(double target, double seconds, Action then) { fadeStep = (target - level) * TickSeconds / seconds; if (fadeStep == 0) fadeStep = -1; afterFade = then; Refresh(); }
  void ApplyVolume() { player.Volume = saved.Volume * saved.Volume * level; }

  void Ended() {
   if (pack != null && !(current.Shelf.Video && place == pack.Items.Count - 1)) { failures = 0; Step(1); }
   else if (current.Shelf.Video) CloseVideo();
   else { player.Position = TimeSpan.Zero; player.Play(); }
  }
  void Tick() {
   if (fadeStep != 0) {
    level = Math.Max(0,level + fadeStep); ApplyVolume();
    if (level <= 0) { var then = afterFade; fadeStep = 0; afterFade = null; if (then != null) then(); return; }
   } else if (pack != null && !current.Shelf.Video && player.Position.TotalSeconds >= packSeconds) { failures = 0; FadeTo(0,PackFadeSeconds,() => Step(1)); }
   ShowPosition();
  }
  void ShowPosition() {
   var seek = Get<Slider>("Seek"); if (!player.NaturalDuration.HasTimeSpan) { Get<TextBlock>("Time").Text = ""; return; }
   double total = player.NaturalDuration.TimeSpan.TotalSeconds; updatingSeek = true; seek.Maximum = total; seek.Value = player.Position.TotalSeconds; updatingSeek = false;
   Get<TextBlock>("Time").Text = Library.Clock(player.Position.TotalSeconds) + " / " + Library.Clock(total);
  }

  void Say(string name, string detail) { Get<Run>("NowName").Text = name; Get<Run>("NowTrack").Text = detail; Get<Run>("NowTrack").Foreground = problem != null ? (Brush)window.FindResource("Danger") : Library.Muted; }
  void Refresh() {
   bool has = current != null, fading = fadeStep != 0, video = has && current.Shelf.Video;
   if (has && current.Airline != null) current.Airline.SetState(true,playing);
   Get<Button>("Play").Content = playing && !fading ? "Pause" : "Play"; Get<Button>("Play").IsEnabled = has; Get<Slider>("Seek").IsEnabled = has;
   Get<Button>("Fade").IsEnabled = playing && !fading; Get<Button>("Fade").Content = fading ? "Fading…" : "Fade out";
   var change = Get<Button>("Change"); change.Content = video ? "Change video" : "Change track"; change.IsEnabled = has && current.Airline != null; change.Visibility = pack == null ? Visibility.Visible : Visibility.Collapsed;
   foreach (string name in new[] { "Previous", "Next" }) Get<Button>(name).Visibility = pack != null ? Visibility.Visible : Visibility.Collapsed;
   if (problem != null) Say("Couldn’t play that",problem);
   else if (!has) Say("Pick an airline or a pack","Boarding music loops until you stop it.");
   else Say(current.Name,(pack != null ? (place + 1) + " of " + pack.Items.Count + " in " + pack.Name + ".  " : "") + current.Track.Title);
   Get<TextBlock>("Now").ToolTip = Get<Run>("NowTrack").Text;
  }

  // The last airline, loaded and paused, so Play always does something.
  void CueLast() {
   current = null; var airline = library.Music.Find(saved.Last ?? "");
   if (airline != null && airline.Track != null && airline.Track.File != null) { current = new Cue { Shelf = library.Music, Airline = airline, Name = airline.Name, Track = airline.Track }; player.Open(new Uri(library.Music.PathOf(airline.Track))); }
  }

  // Video
  bool ViewerOpen { get { return Get<Grid>("Viewer").Visibility == Visibility.Visible; } }
  void ShowViewer(bool on) { if (!on) SetFullScreen(false); Get<Grid>("Viewer").Visibility = on ? Visibility.Visible : Visibility.Collapsed; Get<ScrollViewer>("Scroll").Visibility = on ? Visibility.Hidden : Visibility.Visible; if (on) Get<TextBlock>("ViewerTitle").Text = current.Name; }
  void CloseVideo() {
   if (current == null || !current.Shelf.Video) return;
   request++; LeavePack(); player.Close(); playing = false; fadeStep = 0; timer.Stop(); if (current.Airline != null) current.Airline.SetState(false,false);
   ShowViewer(false); CueLast(); Get<TextBlock>("Time").Text = ""; Refresh();
  }
  void SetFullScreen(bool on) {
   if (on == fullScreen || (on && !ViewerOpen)) return; fullScreen = on;
   if (on) { stateBefore = window.WindowState; CloseFinder(); window.WindowState = WindowState.Normal; window.WindowStyle = WindowStyle.None; window.ResizeMode = ResizeMode.NoResize; window.WindowState = WindowState.Maximized; }
   else { hideBar.Stop(); window.WindowStyle = WindowStyle.SingleBorderWindow; window.ResizeMode = ResizeMode.CanResize; window.WindowState = stateBefore; }
   Get<Border>("Header").Visibility = Get<Border>("ViewerBar").Visibility = on ? Visibility.Collapsed : Visibility.Visible; ShowBar(!on); window.Cursor = null;
  }
  // In full screen the controls appear when the mouse moves and leave again shortly after.
  void ShowBar(bool on) { Get<Border>("Bar").Visibility = on ? Visibility.Visible : Visibility.Collapsed; window.Cursor = on ? null : System.Windows.Input.Cursors.None; hideBar.Stop(); if (on && fullScreen) hideBar.Start(); }
 }
}
