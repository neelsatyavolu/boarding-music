using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;

namespace BoardingMusic {
 /// <summary>Searches YouTube and downloads clips with yt-dlp, ffmpeg and deno, which it fetches itself on first use.</summary>
 public class YouTube {
  const string YtDlp = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/";
  const string Ffmpeg = "https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-win32-x64.gz", FfmpegHash = "8883a3dffbd0a16cf4ef95206ea05283f78908dbfb118f73c83f4951dcc06d77";
  const string Deno = "https://github.com/denoland/deno/releases/download/v2.9.10/deno-x86_64-pc-windows-msvc.zip", DenoHash = "a450f28de01bcad49005eb4a1963883e871c19a0a1f642292882e5d079f3482d";
  const string Loudness = "loudnorm=I=-18:TP=-1.5:LRA=11";                       // evens out the volume between clips
  const int LongestMusicSeconds = 900; static readonly TimeSpan Stale = TimeSpan.FromDays(3);
  const string Limited = "YouTube is limiting downloads from this connection. Try again in a while."; static readonly int[] RetryDelays = { 6000, 15000 };
  readonly string tools; Task setup;
  public YouTube(string tools) { this.tools = tools; }
  string Tool(string name) { return Path.Combine(tools,name); }

  public async Task<List<Found>> Search(string words) {
   bool link = words.StartsWith("http",StringComparison.OrdinalIgnoreCase); Uri uri;
   if (link && !(Uri.TryCreate(words,UriKind.Absolute,out uri) && (uri.Host == "youtu.be" || uri.Host == "youtube.com" || uri.Host.EndsWith(".youtube.com")))) throw new InvalidOperationException("Only YouTube links work here.");
   string json = await Ask("--flat-playlist --no-playlist --dump-single-json -- " + Quote(link ? words : "ytsearch12:" + words),null);
   var root = Library.Json.Deserialize<Dictionary<string,object>>(json); object entries;
   var items = root.TryGetValue("entries",out entries) ? ((System.Collections.IEnumerable)entries).OfType<Dictionary<string,object>>() : new[] { root };
   return items.Where(i => Text(i,"id") != "" && Text(i,"duration") != "").Select(i => new Found { Id = Text(i,"id"), Title = Text(i,"title"), Info = Library.Clock(Convert.ToDouble(i["duration"])) + "   " + Text(i,"channel") }).ToList();
  }
  static string Text(Dictionary<string,object> item, string key) { object value; return item.TryGetValue(key,out value) && value != null ? value.ToString() : ""; }

  /// <summary>Downloads one clip into the shelf's folder and returns its file name.</summary>
  public async Task<string> Fetch(Shelf shelf, Track track, Action<double> progress) {
   string work = Path.Combine(shelf.Folder,"." + track.Id), name = track.Id + (shelf.Video ? ".mp4" : ".m4a");
   Directory.CreateDirectory(work);
   try {
    string format = shelf.Video ? "bv[vcodec^=avc1][height<=720]+ba[ext=m4a]/b[ext=mp4]" : "ba[ext=m4a]/b[ext=mp4]";
    int part = 0; double before = 0;
    await Ask("-f " + Quote(format) + (shelf.Video ? " --merge-output-format mp4" : "") + " --no-playlist --newline --progress --progress-template \"download:PCT %(progress._percent_str)s\" -o " + Quote(Path.Combine(work,"clip.%(ext)s")) + " -- " + Quote(track.Url),line => {
     double value; if (!line.StartsWith("PCT ") || !Double.TryParse(line.Substring(4).Trim().TrimEnd('%'),NumberStyles.Float,CultureInfo.InvariantCulture,out value)) return;
     if (value < before) part = 1; before = value;                              // video first, then its sound
     progress(shelf.Video ? (part == 0 ? value * 0.8 : 80 + value * 0.2) : value);
    });
    string source = Directory.GetFiles(work).FirstOrDefault(f => !f.EndsWith(".part")); if (source == null) throw new InvalidOperationException("YouTube sent nothing for that clip. Try another one.");
    string even = Path.Combine(work,"even" + Path.GetExtension(name));
    await Task.Run(() => Run("ffmpeg.exe","-v error -y -i " + Quote(source) + (shelf.Video ? " -c:v copy" : " -vn -t " + LongestMusicSeconds) + " -map_metadata -1 -af " + Loudness + " -ar 48000 -c:a aac -b:a 160k -movflags +faststart " + Quote(even),null));
    string target = Path.Combine(shelf.Folder,name); if (File.Exists(target)) File.Delete(target); File.Move(even,target); return name;
   } finally { try { Directory.Delete(work,true); } catch (IOException) { /* a scanner may still hold it; the next download of this clip reuses it */ } }
  }

  // A limited connection often works again moments later, so wait and retry twice. Any other failure with an
  // old yt-dlp gets one retry with the newest one, because YouTube changes often.
  async Task<string> Ask(string arguments, Action<string> onLine) {
   await Ready(); string all = "--no-warnings --encoding utf-8 --js-runtimes " + Quote("deno:" + Tool("deno.exe")) + " --ffmpeg-location " + Quote(tools) + " " + arguments;
   for (int attempt = 1; ; attempt++) {
    bool limited;
    try { return await Task.Run(() => Run("yt-dlp.exe",all,onLine)); }
    catch (InvalidOperationException e) { limited = e.Message == Limited; if (limited ? attempt > RetryDelays.Length : DateTime.Now - File.GetLastWriteTime(Tool("yt-dlp.exe")) < Stale) throw; }
    if (limited) await Task.Delay(RetryDelays[attempt - 1]); else await GetYtDlp();
   }
  }

  Task Ready() { if (setup == null || setup.IsFaulted) setup = Setup(); return setup; }
  async Task Setup() {
   Directory.CreateDirectory(tools); ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
   if (!File.Exists(Tool("yt-dlp.exe"))) await GetYtDlp();
   if (!File.Exists(Tool("ffmpeg.exe"))) await Install("ffmpeg.exe",Ffmpeg,FfmpegHash,(from,to) => { using (var zip = new GZipStream(File.OpenRead(from),CompressionMode.Decompress)) using (var file = File.Create(to)) zip.CopyTo(file); });
   if (!File.Exists(Tool("deno.exe"))) await Install("deno.exe",Deno,DenoHash,(from,to) => { using (var zip = ZipFile.OpenRead(from)) zip.GetEntry("deno.exe").ExtractToFile(to,true); });
  }
  async Task GetYtDlp() {
   string sums; using (var web = new WebClient()) sums = await web.DownloadStringTaskAsync(YtDlp + "SHA2-256SUMS");
   string line = sums.Split('\n').First(l => l.Trim().EndsWith(" yt-dlp.exe"));
   await Install("yt-dlp.exe",YtDlp + "yt-dlp.exe",line.Split(' ')[0],(from,to) => File.Copy(from,to,true));
   File.SetLastWriteTime(Tool("yt-dlp.exe"),DateTime.Now);
  }
  async Task Install(string name, string url, string hash, Action<string,string> unpack) {
   string part = Tool(name + ".part"), fresh = Tool(name + ".new");
   using (var web = new WebClient()) await web.DownloadFileTaskAsync(url,part);
   await Task.Run(() => {
    using (var sha = SHA256.Create()) using (var file = File.OpenRead(part)) if (!String.Equals(BitConverter.ToString(sha.ComputeHash(file)).Replace("-",""),hash,StringComparison.OrdinalIgnoreCase)) throw new InvalidOperationException(name + " did not match its published checksum, so it was not used.");
    unpack(part,fresh); if (File.Exists(Tool(name))) File.Delete(Tool(name)); File.Move(fresh,Tool(name)); File.Delete(part);
   });
  }

  static string Quote(string value) { return "\"" + value.Replace("\"","") + "\""; }
  string Run(string name, string arguments, Action<string> onLine) {
   var info = new ProcessStartInfo(Tool(name),arguments) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, RedirectStandardError = true, StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8 };
   using (var process = Process.Start(info)) {
    var errors = process.StandardError.ReadToEndAsync(); var output = new StringBuilder(); string line;
    while ((line = process.StandardOutput.ReadLine()) != null) { output.AppendLine(line); if (onLine != null) onLine(line); }
    process.WaitForExit(); if (process.ExitCode != 0) throw new InvalidOperationException(Explain(errors.Result)); return output.ToString();
   }
  }
  public static string Explain(string error) {
   if (error.Contains("not a bot") || error.Contains("429")) return Limited;
   if (error.Contains("Video unavailable") || error.Contains("Private video")) return "That video is no longer on YouTube. Pick another one.";
   if (error.Contains("getaddrinfo") || error.Contains("Failed to resolve")) return "Can't reach YouTube. Check the internet connection.";
   return "The download failed. " + error.Trim().Split('\n').Last().Replace("ERROR: ","").Trim();
  }
 }
}
