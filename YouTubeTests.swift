import Foundation

@main struct YouTubeTests {
  static func main() {
    let id = "01234_Z-abc"
    for url in [
      "https://www.youtube.com/watch?list=123&v=", "https://music.youtube.com/watch?v=",
      "https://youtube.com/shorts/", "https://www.youtube.com/live/",
      "https://m.youtube.com/embed/",
    ] {
      precondition(YouTubeVideo.videoID(url + id) == id)
    }
    for url in [
      "https://www.youtube.com/", "https://example.com/watch?v=" + id,
      "https://www.youtube.com/watch?v=short",
      "https://www.youtube.com@other.example/watch?v=" + id,
    ] {
      precondition(YouTubeVideo.videoID(url) == nil)
    }
    let sample = YouTubeVideo(id: id, window: 1, tab: 3).song("(23) Örnek - YouTube Music")
    precondition(
      sample.name == "Örnek" && sample.video?.id == id && sample.url?.host == "i.ytimg.com")
    print("YouTube URL and title tests OK")
  }
}
