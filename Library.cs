using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace BoardingMusic {
 /// <summary>A YouTube clip the catalogue suggests.</summary>
 public class Clip { public string Id { get; set; } public string Title { get; set; } }
 /// <summary>A clip that can be played. File is null until it has been downloaded.</summary>
 public class Track {
  const string Watch = "https://www.youtube.com/watch?v=";
  public string File { get; set; } public string Title { get; set; } public string Url { get; set; }
  [ScriptIgnore] public string Id { get { return Url == null ? "" : Url.Substring(Url.LastIndexOf('=') + 1); } }
  public static Track For(string id, string title) { return new Track { Title = title, Url = Watch + id }; }
  public Track SavedAs(string file) { return new Track { File = file, Title = Title, Url = Url }; }
 }
 public class Saved { public double Volume { get; set; } public string Last { get; set; } }
 public class Found { public string Id { get; set; } public string Title { get; set; } public string Info { get; set; } }

 public class PackItem { public string Code { get; set; } public string Name { get; set; } public string Id { get; set; } public string Title { get; set; } }
 public class Pack : INotifyPropertyChanged {
  public string Kind { get; set; } public string Name { get; set; } public string Note { get; set; } public List<PackItem> Items { get; set; }
  public List<ImageSource> Logos { get; set; }
  public bool Active { get; private set; }
  public string Count { get { return Active ? "Playing" : Items.Count + (Kind == "music" ? " tracks" : " videos"); } }
  public Brush CountBrush { get { return Active ? Library.Signal : Library.Muted; } }
  public string Spoken { get { return Name + ", " + Items.Count + (Kind == "music" ? " tracks" : " videos") + (Active ? ", playing" : ""); } }
  public void SetActive(bool active) { Active = active; if (PropertyChanged != null) PropertyChanged(this,new PropertyChangedEventArgs("")); }
  public event PropertyChangedEventHandler PropertyChanged;
 }

 /// <summary>One airline as it appears on one shelf (music or safety videos).</summary>
 public class Airline : INotifyPropertyChanged {
  public string Code { get; set; } public string Name { get; set; } public string Region { get; set; }
  public Clip Music { get; set; } public Clip Safety { get; set; }
  public ImageSource Logo { get; set; }
  public string Missing { get; set; }
  public Track Track { get; private set; }
  public bool Active { get; private set; }
  bool playing; string loading;
  public string Note { get { return loading ?? (Active ? (playing ? "Playing" : "Paused") : ""); } }
  public Brush NoteBrush { get { return playing || loading != null ? Library.Signal : Library.Muted; } }
  public double PlateOpacity { get { return Track == null ? 0.45 : 1; } }
  public string Hint { get { return Track == null ? Missing + " for " + Name : Track.Title + (Track.File == null ? "\nDownloads the first time you play it" : ""); } }
  public string Spoken { get { return Name + (Track == null ? ", nothing yet" : ", " + (Note == "" ? "ready to play" : Note)); } }
  public void SetTrack(Track track) { Track = track; Changed(); }
  public void SetState(bool active, bool isPlaying) { Active = active; playing = active && isPlaying; Changed(); }
  public void SetLoading(string text) { loading = text; Changed(); }
  void Changed() { if (PropertyChanged != null) PropertyChanged(this,new PropertyChangedEventArgs("")); }
  public event PropertyChangedEventHandler PropertyChanged;
 }

 /// <summary>Everything of one kind: its airlines, packs, folder and the index of what has been downloaded.</summary>
 public class Shelf {
  public readonly bool Video; public readonly string Folder; public readonly List<Airline> Airlines; public readonly List<Pack> Packs;
  readonly Dictionary<string,Track> saved;                                       // by airline code, or by YouTube id for pack-only clips
  readonly Dictionary<string,Task<Track>> running = new Dictionary<string,Task<Track>>();
  readonly Func<Shelf,Track,Action<double>,Task<string>> fetch;

  public Shelf(bool video, string folder, List<Airline> airlines, List<Pack> packs, Func<Shelf,Track,Action<double>,Task<string>> fetch) {
   Video = video; Folder = folder; Airlines = airlines; Packs = packs; this.fetch = fetch;
   Directory.CreateDirectory(folder);
   saved = File.Exists(Index) ? Library.Json.Deserialize<Dictionary<string,Track>>(File.ReadAllText(Index)) : new Dictionary<string,Track>();
   foreach (var airline in airlines) {
    airline.Missing = video ? "Find a safety video" : "Find boarding music";
    var clip = video ? airline.Safety : airline.Music; Track own;
    if (saved.TryGetValue(airline.Code,out own) && Exists(own)) airline.SetTrack(own);
    else if (clip != null) airline.SetTrack(Resolve(clip.Id,clip.Title));
   }
  }
  string Index { get { return Path.Combine(Folder,"library.json"); } }
  public string PathOf(Track track) { return Path.Combine(Folder,Path.GetFileName(track.File)); }
  bool Exists(Track track) { return track.File != null && File.Exists(PathOf(track)); }
  public Airline Find(string code) { return Airlines.FirstOrDefault(a => a.Code == code); }

  /// <summary>The downloaded copy of a clip if there is one, otherwise the clip still to be downloaded.</summary>
  public Track Resolve(string id, string title) { return saved.Values.FirstOrDefault(t => t.Id == id && Exists(t)) ?? Track.For(id,title); }

  /// <summary>Downloads the clip once, however many places ask for it at the same time.</summary>
  public Task<Track> Get(Track track, Action<double> progress) {
   var have = track.File != null ? track : Resolve(track.Id,track.Title);
   if (have.File != null) return Task.FromResult(have);
   Task<Track> task;
   if (!running.TryGetValue(track.Id,out task)) running[track.Id] = task = Download(track,progress);
   return task;
  }
  async Task<Track> Download(Track track, Action<double> progress) {
   try {
    var done = track.SavedAs(await fetch(this,track,progress));
    saved[track.Id] = done; Save();
    foreach (var airline in Airlines.Where(a => a.Track != null && a.Track.File == null && a.Track.Id == track.Id)) airline.SetTrack(done);
    return done;
   } finally { running.Remove(track.Id); }
  }

  /// <summary>Makes the track this airline's own and removes the file it replaces if nothing else uses it.</summary>
  public void Assign(Airline airline, Track track) {
   var old = airline.Track; saved[airline.Code] = track; airline.SetTrack(track);
   if (old != null && old.File != null && old.File != track.File && !Packs.Any(p => p.Items.Any(i => i.Id == old.Id)) && !Airlines.Any(a => a.Track != null && a.Track.File == old.File)) {
    foreach (string key in saved.Where(p => p.Value.File == old.File).Select(p => p.Key).ToList()) saved.Remove(key);
    try { File.Delete(PathOf(old)); } catch (IOException) { /* still open in the player; harmless leftover */ }
   }
   Save();
  }
  void Save() { File.WriteAllText(Index,Library.Json.Serialize(saved)); }
 }

 /// <summary>Loads the catalogue from the app folder and keeps downloads and settings in the data folder.</summary>
 public class Library {
  public static readonly Brush Signal = Frozen(255,199,44), Muted = Frozen(174,180,187);
  public static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 32000000 };
  public readonly Shelf Music, Safety; public readonly YouTube YouTube;
  readonly string app, data; readonly Dictionary<string,ImageSource> logos = new Dictionary<string,ImageSource>();

  static Brush Frozen(byte r, byte g, byte b) { var brush = new SolidColorBrush(Color.FromRgb(r,g,b)); brush.Freeze(); return brush; }

  public Library(string app, string data, Func<Shelf,Track,Action<double>,Task<string>> fetch) {
   this.app = app; this.data = data; YouTube = new YouTube(Path.Combine(data,"Tools"));
   var packs = Read<List<Pack>>("packs.json"); foreach (var pack in packs) pack.Logos = pack.Items.Select(i => i.Code).Distinct().Select(Logo).Where(l => l != null).Take(4).ToList();
   Music = Make(false,"Music",packs,fetch ?? YouTube.Fetch); Safety = Make(true,"Videos",packs,fetch ?? YouTube.Fetch);
  }
  T Read<T>(string name) { return Json.Deserialize<T>(File.ReadAllText(Path.Combine(app,name))); }
  Shelf Make(bool video, string folder, List<Pack> packs, Func<Shelf,Track,Action<double>,Task<string>> fetch) {
   var airlines = Read<List<Airline>>("airlines.json"); foreach (var airline in airlines) airline.Logo = Logo(airline.Code);
   return new Shelf(video,Path.Combine(data,folder),airlines,packs.Where(p => p.Kind == (video ? "safety" : "music")).ToList(),fetch);
  }
  ImageSource Logo(string code) {
   ImageSource known; if (logos.TryGetValue(code,out known)) return known;
   string path = Path.Combine(app,"logos",code + ".png"); if (!File.Exists(path)) return null;
   var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad; image.UriSource = new Uri(path); image.EndInit(); image.Freeze();
   return logos[code] = image;
  }

  string SettingsPath { get { return Path.Combine(data,"settings.json"); } }
  public Saved LoadSettings() { return File.Exists(SettingsPath) ? Json.Deserialize<Saved>(File.ReadAllText(SettingsPath)) : new Saved { Volume = 0.6, Last = "BA" }; }
  public void SaveSettings(Saved saved) { File.WriteAllText(SettingsPath,Json.Serialize(saved)); }
  public static string Clock(double seconds) { var t = TimeSpan.FromSeconds(seconds); return t.TotalHours >= 1 ? t.ToString(@"h\:mm\:ss") : t.ToString(@"m\:ss"); }
 }
}
