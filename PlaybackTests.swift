import Foundation

@main struct PlaybackTests {
  static func main() {
    let media = Media()
    func track(_ player: Player, _ playing: Bool) -> Song {
      Song(id: player, name: "Test", artist: "A", playing: playing, seconds: 8, duration: 200)
    }
    func waves(_ chrome: Bool = false) -> Bool {
      media.showsWaves(outputRunning: true, chromeRunning: chrome)
    }
    for player in [Player.spotify, .music, .youtube] {
      media.songs = [track(player, true)]
      precondition(waves())
      let source = media.songs[0]
      precondition(source.position(at: 0.5) == 100)
      precondition(source.position(at: -0.3) == 0)
      precondition(source.position(at: 1.1)! < source.duration)
      precondition(source.position(at: .nan) == nil)
      var unknown = source
      unknown.duration = 0
      precondition(unknown.position(at: 0.4) == nil)
      let token = media.anticipateToggle(player)
      precondition(!waves())
      let paused = media.songs[0]
      precondition(paused.elapsed(Date().addingTimeInterval(3)) == paused.seconds)
      media.commandFailed(player, token: token)
      precondition(waves())
      let old = media.anticipateToggle(player)
      precondition(!waves())
      media.anticipateToggle(player)
      media.commandFailed(player, token: old)
      precondition(waves())
      media.stop()
    }
    media.songs = [track(.spotify, true), track(.music, true)]
    media.receivePlayback(.spotify, info: ["Player State": "Paused"])
    precondition(waves())
    media.receivePlayback(.music, info: ["Player State": "Stopped"])
    precondition(!waves())
    media.songs.append(YouTubeVideo(id: "abcde123456", window: 1, tab: 1).song("Test"))
    precondition(!waves() && waves(true))
    media.receivePlayback(.spotify, info: ["PlayerState": "Playing"])
    precondition(waves())
    media.receivePlayback(.spotify, info: ["Player State": "Paused"])
    precondition(!waves())
    print("Pause, resume, failed command, rapid changes, other players and idle YouTube passed")
  }
}
