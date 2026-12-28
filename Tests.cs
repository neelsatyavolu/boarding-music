using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace BoardingMusic {
 static class Tests {
  public static void Wait(Func<bool> done, double seconds) { var end = DateTime.Now.AddSeconds(seconds); while (!done() && DateTime.Now < end) { Dispatcher.CurrentDispatcher.Invoke(DispatcherPriority.Background,new Action(() => { })); System.Threading.Thread.Sleep(10); } }

  static string Probe(string path) {
   var player = new MediaPlayer { Volume = 0 }; string error = null; bool opened = false;
   player.MediaOpened += (s,e) => opened = true; player.MediaFailed += (s,e) => error = e.ErrorException.Message;
   player.Open(new Uri(path)); player.Play(); Wait(() => error != null || (opened && player.Position.TotalSeconds > 0.05),8);
   string result = error ?? (opened && player.NaturalDuration.HasTimeSpan && player.Position.TotalSeconds > 0 ? "ok " + Library.Clock(player.NaturalDuration.TimeSpan.TotalSeconds) + (player.HasVideo ? " " + player.NaturalVideoWidth + "x" + player.NaturalVideoHeight : "") : "did not start");
   player.Close(); return result;
  }
  static int Report(string output, List<string> lines, int bad) { lines.Insert(0,bad == 0 ? "PASS" : "FAIL " + bad); File.WriteAllLines(output,lines); return bad; }

  /// <summary>Silently opens everything that has been downloaded.</summary>
  public static int CheckLibrary(Library library, string output) {
   var lines = new List<string>(); int bad = 0;
   foreach (var shelf in new[] { library.Music, library.Safety }) {
    var tracks = shelf.Airlines.Where(a => a.Track != null).Select(a => a.Track).Concat(shelf.Packs.SelectMany(p => p.Items).Select(i => shelf.Resolve(i.Id,i.Title))).GroupBy(t => t.Id).Select(g => g.First()).ToList();
    foreach (var track in tracks.Where(t => t.File != null)) { string result = Probe(shelf.PathOf(track)); if (!result.StartsWith("ok")) bad++; lines.Add(track.File + " " + result); }
    lines.Add((shelf.Video ? "videos" : "music") + ": " + tracks.Count(t => t.File != null) + " of " + tracks.Count + " downloaded");
   }
   return Report(output,lines,bad);
  }

  /// <summary>One real search, one track and one video, into a scratch folder.</summary>
  public static int CheckYouTube(string app, string output) {
   var lines = new List<string>(); int bad = 0; string data = Path.Combine(Path.GetTempPath(),"BoardingMusic-check");
   try {
    var library = new Library(app,data,null); lines.Add("search returned " + library.YouTube.Search("British Airways boarding music").Result.Count);
    foreach (var shelf in new[] { library.Music, library.Safety }) {
     double last = 0; var clip = shelf.Video ? shelf.Find("PC").Safety : shelf.Find("JU").Music;
     string file = library.YouTube.Fetch(shelf,Track.For(clip.Id,clip.Title),p => last = p).Result, result = Probe(Path.Combine(shelf.Folder,file)); if (!result.StartsWith("ok")) bad++; lines.Add(file + " " + last + "% " + result);
    }
   } catch (Exception e) { bad++; lines.Add(e.GetBaseException().ToString()); }
   return Report(output,lines,bad);
  }

  public static int Run(string app, string output) {
   string data = Path.Combine(Path.GetTempPath(),"BoardingMusic-test"), clips = Path.Combine(app,"..","tests"); if (Directory.Exists(data)) Directory.Delete(data,true);
   var lines = new List<string>(); int bad = 0; Action<bool,string> check = (ok,what) => { if (!ok) bad++; lines.Add((ok ? "ok   " : "FAIL ") + what); };
   System.Threading.SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext());
   try { new App.Drive(app,data,clips,check).All(); } catch (Exception e) { check(false,e.ToString()); }
   return Report(output,lines,bad);
  }
 }

 public partial class App {
  /// <summary>Drives the real controls in a window placed off-screen, muted and without taking focus. Downloads are faked.</summary>
  internal class Drive {
   readonly Action<bool,string> check; readonly Library library; readonly App app; readonly string home, data, clips;
   readonly List<string> asked = new List<string>(); readonly HashSet<string> broken = new HashSet<string>(); int delay = 50;
   public Drive(string home, string data, string clips, Action<bool,string> check) {
    this.check = check; this.home = home; this.data = data; this.clips = clips; library = new Library(home,data,Fetch); app = new App(library);
   }
   async Task<string> Fetch(Shelf shelf, Track track, Action<double> progress) {
    asked.Add(track.Id); progress(40); await Task.Delay(delay); if (broken.Contains(track.Id)) throw new InvalidOperationException("no such video");
    string name = track.Id + (shelf.Video ? ".mp4" : ".m4a"); File.Copy(Path.Combine(clips,shelf.Video ? "bars.mp4" : "tone.m4a"),Path.Combine(shelf.Folder,name),true); return name;
   }
   void Click(string name) { app.Get<Button>(name).RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); }
   void Item(string list, Func<object,bool> which) { Tests.Wait(() => false,0.05); var all = new List<Button>(); Collect(app.Get<ItemsControl>(list),all); all.First(b => which(b.Tag)).RaiseEvent(new RoutedEventArgs(Button.ClickEvent)); }
   void Tile(string code) { Item(app.shelf.Find(code).Track == null ? "Missing" : "Ready",t => ((Airline)t).Code == code); }
   void PackNamed(string name) { Item("Packs",t => ((Pack)t).Name.StartsWith(name)); }
   static void Collect(DependencyObject root, List<Button> into) { for (int i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++) { var child = VisualTreeHelper.GetChild(root,i); if (child is Button) into.Add((Button)child); else Collect(child,into); } }
   bool On(string code) { return app.playing && app.current != null && app.current.Airline != null && app.current.Airline.Code == code && app.fadeStep == 0 && app.player.Position.TotalSeconds > 0.1; }
   bool Await(string code) { Tests.Wait(() => On(code),6); return On(code); }
   string Now { get { return app.Get<Run>("NowName").Text + " | " + app.Get<Run>("NowTrack").Text; } }

   public void All() {
    var window = app.window; window.WindowStartupLocation = WindowStartupLocation.Manual; window.Left = -6000; window.Top = 0; window.ShowActivated = false; window.ShowInTaskbar = false; window.Show();
    app.Get<Slider>("Volume").Value = 0; Airlines(); Packs(); Videos(); Files(); window.Close();
   }
   void Airlines() {
    check(!app.Get<Button>("Play").IsEnabled && app.current == null,"a fresh install starts with nothing loaded");
    delay = 600; Tile("BA"); check(app.shelf.Find("BA").Note != "" && !app.playing,"the first click on an airline shows it downloading"); check(Await("BA"),"and then plays it"); delay = 50;
    Tile("LH"); check(Await("LH"),"clicking another airline switches"); check(library.Music.Airlines.Count(a => a.Active) == 1,"only one airline is marked active");
    asked.Clear(); Tile("BA"); check(Await("BA") && asked.Count == 0,"a saved track is not downloaded again");
    app.Get<Slider>("Seek").Value = 6; Tests.Wait(() => app.player.Position.TotalSeconds > 6,4); check(app.player.Position.TotalSeconds >= 6,"the position slider seeks");
    app.player.Position = TimeSpan.FromSeconds(11.3); Tests.Wait(() => app.player.Position.TotalSeconds < 5,8); Tests.Wait(() => app.player.Position.TotalSeconds > 0.2,3); check(On("BA") && app.player.Position.TotalSeconds < 5,"an airline's track loops");
    Click("Play"); check(!app.playing,"pause"); Click("Play"); check(app.playing,"resume");
    Click("Fade"); Tests.Wait(() => !app.playing,14); check(!app.playing && app.level <= 0,"fade out ends paused"); Click("Play"); check(app.playing && app.level == 1,"play after a fade is back at full level");
    app.Get<TextBox>("Search").Text = "BA"; check(((Airline)app.Get<ItemsControl>("Ready").Items[0]).Code == "BA","searching BA lists British Airways first"); check(app.Get<StackPanel>("PackArea").Visibility == Visibility.Collapsed,"packs make way for search results"); app.Get<TextBox>("Search").Text = "";
    broken.Add(library.Music.Find("QF").Music.Id); Tile("QF"); Tests.Wait(() => app.problem != null,4); check(app.problem != null && Now.Contains("no such video"),"a failed download says why"); check(library.Music.Find("QF").Note == "","and the tile stops showing progress"); broken.Clear();
    // Two quick clicks: the later one wins even if the earlier download finishes last.
    delay = 500; Tile("KL"); delay = 50; Tile("AF"); check(Await("AF"),"the last click wins"); Tests.Wait(() => false,0.8); check(On("AF"),"and a slower download does not take over"); check(library.Music.Find("KL").Track.File != null,"but is kept");
   }
   void Packs() {
    var pack = library.Music.Packs[0]; Func<int,string> code = i => pack.Items[i].Code;
    PackNamed(pack.Name); check(Await(code(0)),"a pack starts with its first track"); check(pack.Active && Now.Contains("1 of " + pack.Items.Count),"the bar shows the place in the pack");
    check(app.Get<Button>("Next").Visibility == Visibility.Visible && app.Get<Button>("Change").Visibility == Visibility.Collapsed,"a pack shows Previous and Next");
    Click("Next"); check(Await(code(1)),"next"); Click("Previous"); check(Await(code(0)),"previous"); Click("Previous"); check(Await(code(pack.Items.Count - 1)),"previous from the first wraps to the last");
    app.player.Position = TimeSpan.FromSeconds(11.3); check(Await(code(0)),"a pack moves on when a track ends");
    app.packSeconds = 0.5; Tests.Wait(() => app.place == 1,6); app.packSeconds = 300; check(app.place == 1 && Await(code(1)),"a long track fades into the next one");
    broken.Add(pack.Items[3].Id); var clip = pack.Items[3]; if (library.Music.Resolve(clip.Id,"").File != null) File.Delete(Path.Combine(library.Music.Folder,library.Music.Resolve(clip.Id,"").File));
    Click("Next"); Await(code(2)); Click("Next"); check(Await(code(4)),"a clip that fails is skipped"); broken.Clear();
    Tile("LH"); check(Await("LH") && !pack.Active && app.pack == null,"picking an airline leaves the pack");
    foreach (var p in library.Music.Packs.Concat(library.Safety.Packs)) check(p.Logos.Count > 0 && p.Items.All(i => i.Id.Length == 11 && i.Title != ""),"pack is complete: " + p.Name);
   }
   void Videos() {
    app.Get<RadioButton>("SafetyTab").IsChecked = true; check(On("LH"),"music carries on while browsing safety videos"); check(app.Get<ItemsControl>("Packs").Items.Count == library.Safety.Packs.Count,"safety videos have their own packs");
    Tile("BA"); check(Await("BA") && app.ViewerOpen && app.player.HasVideo && app.picture.Rect.Width == 320,"a safety video opens in the viewer");
    app.SetFullScreen(true); check(app.fullScreen && app.Get<Border>("Header").Visibility == Visibility.Collapsed && app.window.WindowStyle == WindowStyle.None,"full screen"); app.SetFullScreen(false); check(app.Get<Border>("Header").Visibility == Visibility.Visible && app.Get<Border>("Bar").Visibility == Visibility.Visible && app.window.WindowState == WindowState.Normal,"and back"); app.window.Left = -6000;
    app.player.Position = TimeSpan.FromSeconds(5.5); Tests.Wait(() => !app.ViewerOpen,5); check(!app.ViewerOpen && !app.playing && app.current.Airline.Code == "LH","a video closes when it ends, with the last music cued");
    var pack = library.Safety.Packs[0]; PackNamed(pack.Name); Tests.Wait(() => app.playing && app.place == 0 && app.player.HasVideo,5); Click("Next"); Tests.Wait(() => app.current.Name == pack.Items[1].Name && app.playing && app.fadeStep == 0,5); check(app.current.Name == "Virgin America" && app.current.Airline == null && app.ViewerOpen,"a pack can include an airline that has no tile");
    Click("CloseVideo"); check(!app.ViewerOpen && app.pack == null && !pack.Active,"closing the video ends the pack");
    Tile("EK"); Await("EK"); app.Get<RadioButton>("MusicTab").IsChecked = true; check(!app.ViewerOpen && !app.playing,"going back to music closes the video");
   }
   void Files() {
    var ba = library.Music.Find("BA"); string old = library.Music.PathOf(ba.Track); app.player.Close();
    var mine = library.Music.Get(Track.For("abcdefghijk","Mine"),p => { }); Tests.Wait(() => mine.IsCompleted,3); library.Music.Assign(ba,mine.Result); check(File.Exists(old),"a replaced track that a pack uses is kept");
    var lh = library.Music.Find("LH"); old = library.Music.PathOf(lh.Track); library.Music.Assign(lh,mine.Result); check(!File.Exists(old),"one that nothing uses is removed");
    var again = new Library(home,data,Fetch); check(again.Music.Find("BA").Track.Title == "Mine" && again.Music.Find("BA").Track.File != null,"choices survive a restart"); check(again.Safety.Find("EK").Track.File != null,"and so do downloads");
    check(YouTube.Explain("ERROR: [youtube] x: Sign in to confirm you’re not a bot").StartsWith("YouTube is limiting"),"YouTube's limit is explained");
   }
  }

  // Off-screen pictures for checking the layout without opening a window.
  void Preview(string folder) {
   Directory.CreateDirectory(folder); Shot(folder,"music",1240,820);
   Action<string,string> pretend = (code,packName) => { pack = shelf.Packs.FirstOrDefault(p => p.Name == packName); if (pack != null) pack.SetActive(true); var a = shelf.Find(code); current = new Cue { Shelf = shelf, Airline = a, Name = a.Name, Track = a.Track }; playing = true; Refresh(); };
   pretend("BA",null); Shot(folder,"playing",1240,820); current.Airline.SetState(false,false); pretend("SQ",shelf.Packs[0].Name); Shot(folder,"pack",1240,820); Shot(folder,"narrow",820,560); Shot(folder,"wide",2560,1400);
   Get<ScrollViewer>("Scroll").ScrollToEnd(); Shot(folder,"end",1240,820); LeavePack(); current = null; playing = false; Refresh(); Get<RadioButton>("SafetyTab").IsChecked = true; Shot(folder,"safety",1240,820); Shot(folder,"safety-narrow",820,560);
   var ba = shelf.Find("BA"); if (ba.Track != null && ba.Track.File != null) { player.Volume = 0; saved.Volume = 0; Start(new Cue { Shelf = shelf, Airline = ba, Name = ba.Name, Track = ba.Track }); player.Position = TimeSpan.FromSeconds(40); Tests.Wait(() => false,3); Shot(folder,"video",1240,820); }
   player.Close();
  }
  void Shot(string folder, string name, int width, int height) {
   var content = (FrameworkElement)window.Content;
   for (int pass = 0; pass < 3; pass++) { content.Measure(new Size(width,height)); content.Arrange(new Rect(0,0,width,height)); content.UpdateLayout(); window.Dispatcher.Invoke(DispatcherPriority.Background,new Action(() => { })); }
   var visual = new DrawingVisual(); using (var context = visual.RenderOpen()) { context.DrawRectangle(window.Background,null,new Rect(0,0,width,height)); context.DrawRectangle(new VisualBrush(content) { Viewbox = new Rect(0,0,width,height), ViewboxUnits = BrushMappingMode.Absolute },null,new Rect(0,0,width,height)); }
   var bitmap = new RenderTargetBitmap(width,height,96,96,PixelFormats.Pbgra32); bitmap.Render(visual);
   var encoder = new PngBitmapEncoder(); encoder.Frames.Add(BitmapFrame.Create(bitmap)); using (var stream = File.Create(Path.Combine(folder,name + ".png"))) encoder.Save(stream);
  }
 }
}
