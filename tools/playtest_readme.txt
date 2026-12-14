UNTITLED JOJO GAME - PLAYTEST BUILD

1. Unzip this whole folder somewhere (not inside the zip viewer).
2. Double-click StandGame.exe.
   If Windows says "Windows protected your PC", click More info, then Run anyway.
   (The game isn't signed, so Windows doesn't know it yet.)

PLAYING TOGETHER (Tailscale)
- Both players install Tailscale (tailscale.com/download) and sign in to the same tailnet,
  or the host shares their machine with you from the Tailscale admin page.
- HOST: open the game. Your Tailscale IP is shown under the Host button.
  Press Copy, send it to your friend, then press Host.
  (It also shows in the top corner while you're hosting.)
  The first time, Windows Firewall asks about StandGame. Tick BOTH Private and Public
  and click Allow (Tailscale often counts as a public network).
- JOIN: paste your friend's IP into "Friend's IP" and press Join.
  The game remembers the last IP you joined.
- Both players need the same build: check that version.txt matches.

CONTROLS
- WASD / left stick: move     Mouse / right stick: camera
- Space / A: jump             Shift / click left stick: sprint
- Esc / View (Back) button: free the mouse

SOMETHING WRONG?
- Crashes, especially when the arena loads: run "Safe Mode.bat" instead. It uses a
  simpler graphics mode and shows a log window.
- After a crash, the next launch offers to send a crash report. Please press Send.
- "Couldn't reach the host": check the IP, that the host pressed Host first,
  and that both of you show as connected in Tailscale.
- StandGame.console.exe runs the same game with a log window. Send a screenshot of it.
