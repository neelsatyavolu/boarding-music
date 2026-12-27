using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace BoardingMusic {
 public class Track { public string File { get; set; } public string Title { get; set; } public string Url { get; set; } }
 public class Saved { public double Volume { get; set; } public string Last { get; set; } }
 public class Found { public string Id { get; set; } public string Title { get; set; } public string Info { get; set; } }

 public class Airline : INotifyPropertyChanged {
  public string Code { get; set; }
  public string Name { get; set; }
  public string Region { get; set; }
  public ImageSource Logo { get; set; }
  public Track Track { get; private set; }
  public bool Active { get; private set; }
  bool playing;
  public string Note { get { return Active ? (playing ? "Playing" : "Paused") : ""; } }
  public Brush NoteBrush { get { return playing ? Library.Signal : Library.Muted; } }
  public double PlateOpacity { get { return Track == null ? 0.45 : 1; } }
  public string Hint { get { return Track == null ? "Find boarding music for " + Name : Track.Title; } }
  public string Spoken { get { return Name + (Track == null ? ", no music yet" : ", " + (Active ? Note : "ready to play")); } }
  public void SetTrack(Track track) { Track = track; Changed(); }
  public void SetState(bool active, bool isPlaying) { Active = active; playing = active && isPlaying; Changed(); }
  void Changed() { if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs("")); }
  public event PropertyChangedEventHandler PropertyChanged;
 }

 /// <summary>Airlines, logos and downloaded tracks, all stored next to the exe.</summary>
 public class Library {
  public static readonly Brush Signal = Frozen(255,199,44), Muted = Frozen(174,180,187);
  static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = 32000000 };
  public readonly string Root, Music;
  public readonly List<Airline> Airlines;
  readonly Dictionary<string,Track> tracks;

  static Brush Frozen(byte r, byte g, byte b) { var brush = new SolidColorBrush(Color.FromRgb(r,g,b)); brush.Freeze(); return brush; }

  public Library(string root) {
   Root = root; Music = Path.Combine(root,"Music"); Directory.CreateDirectory(Music);
   Airlines = Json.Deserialize<List<Airline>>(File.ReadAllText(Path.Combine(root,"airlines.json")));
   string index = Path.Combine(Music,"library.json");
   tracks = File.Exists(index) ? Json.Deserialize<Dictionary<string,Track>>(File.ReadAllText(index)) : new Dictionary<string,Track>();
   foreach (var airline in Airlines) {
    airline.Logo = LoadLogo(airline.Code);
    Track track;
    if (tracks.TryGetValue(airline.Code,out track) && File.Exists(PathOf(track))) airline.SetTrack(track);
   }
  }

  public string PathOf(Track track) { return Path.Combine(Music,Path.GetFileName(track.File)); }

  ImageSource LoadLogo(string code) {
   string path = Path.Combine(Root,"logos",code + ".png");
   if (!File.Exists(path)) return null;
   var image = new BitmapImage(); image.BeginInit(); image.CacheOption = BitmapCacheOption.OnLoad; image.UriSource = new Uri(path); image.EndInit(); image.Freeze();
   return image;
  }

  public Saved LoadSettings() {
   string path = Path.Combine(Root,"settings.json");
   return File.Exists(path) ? Json.Deserialize<Saved>(File.ReadAllText(path)) : new Saved { Volume = 0.6, Last = "BA" };
  }
  public void SaveSettings(Saved saved) { File.WriteAllText(Path.Combine(Root,"settings.json"),Json.Serialize(saved)); }

  /// <summary>Points the airline at a new track and removes the file it replaces.</summary>
  public void Assign(Airline airline, Track track) {
   var old = airline.Track;
   tracks[airline.Code] = track;
   File.WriteAllText(Path.Combine(Music,"library.json"),Json.Serialize(tracks));
   airline.SetTrack(track);
   if (old != null && old.File != track.File) { try { File.Delete(PathOf(old)); } catch (IOException) { /* still open in the player; harmless leftover */ } }
  }

  public async Task<List<Found>> Search(string words) {
   bool link = words.StartsWith("http",StringComparison.OrdinalIgnoreCase);
   if (link) { Uri uri; if (!Uri.TryCreate(words,UriKind.Absolute,out uri) || !(uri.Host == "youtu.be" || uri.Host == "youtube.com" || uri.Host.EndsWith(".youtube.com"))) throw new InvalidOperationException("Only YouTube links work here."); }
   string target = link ? words : "ytsearch12:" + words.Replace("\"","");
   string json = await Run("--flat-playlist --no-playlist --dump-single-json -- " + Quote(target),null);
   var root = Json.Deserialize<Dictionary<string,object>>(json);
   object entries;
   var items = root.TryGetValue("entries",out entries) ? ((System.Collections.IEnumerable)entries).OfType<Dictionary<string,object>>() : new[] { root };
   return items.Where(i => Text(i,"id") != "" && Text(i,"duration") != "").Select(i => new Found { Id = Text(i,"id"), Title = Text(i,"title"), Info = Clock(Convert.ToDouble(i["duration"])) + "   " + Text(i,"channel") }).ToList();
  }
  static string Text(Dictionary<string,object> item, string key) { object value; return item.TryGetValue(key,out value) && value != null ? value.ToString() : ""; }
  public static string Clock(double seconds) { var t = TimeSpan.FromSeconds(seconds); return t.TotalHours >= 1 ? t.ToString(@"h\:mm\:ss") : t.ToString(@"m\:ss"); }

  public async Task<Track> Download(Airline airline, Found found, Action<double> progress) {
   string name = airline.Code + "-" + DateTime.Now.ToString("yyyyMMddHHmmss");
   await Run("-f \"bestaudio[ext=m4a]/best[ext=mp4]\" --no-playlist --newline --progress --progress-template \"download:PCT %(progress._percent_str)s\" -o " + Quote(Path.Combine(Music,name + ".%(ext)s")) + " -- " + Quote("https://www.youtube.com/watch?v=" + found.Id), line => {
    double value; if (line.StartsWith("PCT ") && Double.TryParse(line.Substring(4).Trim().TrimEnd('%'),System.Globalization.NumberStyles.Float,System.Globalization.CultureInfo.InvariantCulture,out value)) progress(value);
   });
   string file = Directory.GetFiles(Music,name + ".*").FirstOrDefault(f => !f.EndsWith(".part"));
   if (file == null) throw new InvalidOperationException("YouTube sent no audio for that video. Try another one.");
   return new Track { File = Path.GetFileName(file), Title = found.Title, Url = "https://www.youtube.com/watch?v=" + found.Id };
  }

  static string Quote(string value) { return "\"" + value.Replace("\"","") + "\""; }

  Task<string> Run(string arguments, Action<string> onLine) {
   return Task.Run(() => {
    string exe = Path.Combine(Root,"yt-dlp.exe");
    if (!File.Exists(exe)) throw new FileNotFoundException("yt-dlp.exe is missing from the app folder, so YouTube search can't run.");
    var info = new ProcessStartInfo(exe,"--no-warnings --encoding utf-8 --js-runtimes node " + arguments) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8 };
    using (var process = Process.Start(info)) {
     var errors = process.StandardError.ReadToEndAsync(); var output = new StringBuilder(); string line;
     while ((line = process.StandardOutput.ReadLine()) != null) { output.AppendLine(line); if (onLine != null) onLine(line); }
     process.WaitForExit();
     if (process.ExitCode != 0) throw new InvalidOperationException("YouTube request failed. " + errors.Result.Trim().Split('\n').Last().Replace("ERROR: ",""));
     return output.ToString();
    }
   });
  }
 }
}
