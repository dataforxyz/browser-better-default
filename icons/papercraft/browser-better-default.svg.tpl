<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>Browser Better Default</title>
  <desc>A globe seen from the front, as Browser's: a disc in the main color with meridians and parallels and a highlight band at its equator, with a dark round badge on its corner holding a forked arrow in the main color, each piece with a hard shadow.</desc>
  <defs>
    <linearGradient id="main" x1="0" y1="0" x2="1" y2="1">
      <stop stop-color="{{ icon_main }}"/>
      <stop offset="1" stop-color="{{ icon_main_end }}"/>
    </linearGradient>
    <clipPath id="globe">
      <circle cx="226" cy="222" r="150"/>
    </clipPath>
  </defs>
  <g transform="translate(256 256) scale(1.2) translate(-256 -256)">
    <!-- The globe, moved up and over to make room for the badge. -->
    <circle cx="226" cy="222" r="150" fill="{{ icon_shadow }}" transform="translate(0 10)"/>
    <circle cx="226" cy="222" r="150" fill="url(#main)"/>
    <g clip-path="url(#globe)">
      <rect x="70" y="207" width="312" height="30" fill="{{ icon_mark }}"/>
      <g fill="none" stroke="{{ icon_shadow }}" stroke-width="13" opacity=".35">
        <ellipse cx="226" cy="222" rx="64" ry="150"/>
        <path d="M226 72V372M76 142H376M76 302H376"/>
      </g>
    </g>
    <!-- The badge: one link, two ways to go. -->
    <circle cx="374" cy="370" r="80" fill="{{ icon_shadow }}" transform="translate(0 8)"/>
    <circle cx="374" cy="370" r="80" fill="{{ icon_body }}" stroke="{{ icon_edge }}" stroke-width="3"/>
    <g fill="none" stroke-width="16" stroke-linecap="round" stroke-linejoin="round">
      <path d="M374 418V380L340 336M374 380L408 336M338 362V334H366M410 362V334H382" stroke="{{ icon_shadow }}" transform="translate(0 6)"/>
      <path d="M374 418V380L340 336M374 380L408 336M338 362V334H366M410 362V334H382" stroke="url(#main)"/>
    </g>
  </g>
</svg>
