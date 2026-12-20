# Alfred

[Alfred 6](https://alfred.app) is far superior to Spotlight.

1. Light speed responsiveness.
2. Clipboard and snippets management.
3. Spotify integration with my [nhooyr/Spotify.alfredworkflow](https://github.com/nhooyr/Spotify.alfredworkflow).
4. Terminal.app integration with my [./Terminal.alfredworkflow](./Terminal.alfredworkflow) that uses my
   [../term/termapp](../term/termapp).
   - Its `$` keyword allows opening a terminal window with an optional command.
   - Allows opening a new terminal window with a hotkey.
   - Opens the terminal window without the command echo. E.g. run:
   ```sh
   osascript -e 'tell application "Terminal"
       do script "echo Hello World"
   end tell'
   ```
   ![img](https://github.com/user-attachments/assets/1f088401-b63f-4342-80b2-457da98eec20)
   See the extra command echo at the second line? My [../term/termapp](../term/termapp) avoids that by waiting
   until terminal echo is turned off by the shell before sending the input command.
5. Dictionary.app integration.
6. Advanced calculator syntax with GCMathParser.
7. https://alfred.app/workflows/alfredapp/
   - I have 38 of these installed.
8. Numerous polished details and thoughtful touches.

Apple should buy out Alfred and blanket replace Spotlight. It's that good.
