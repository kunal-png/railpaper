// Single source of truth for every world: the prompts that paint its layers and
// the numbers the engine uses to composite them. Read by both the browser engine
// and scripts/gen-assets.mjs.

export const STYLE =
  'Photorealistic cinematic matte painting, as if photographed on 35mm film from a moving train window. ' +
  'Natural light, strong atmospheric perspective, crisp detail, rich but believable colour. ' +
  'No railway, no train, no window frame, no people, no text, no watermark, no border.';

export const COMPOSITION =
  'Wide panoramic landscape with three clearly separated depth planes: (1) a distant range across the upper middle, ' +
  '(2) a mid-distance band, (3) a close foreground band along the bottom third. ' +
  'The horizon sits at about 55% of the image height. The scene continues evenly across the full width with no centred ' +
  'focal point, and the left and right edges continue into each other so the panorama can be tiled horizontally.';

// key: the flat colour the layer background is painted in before being keyed out.
// Magenta for green worlds; green for pink/purple worlds.
export const WORLDS = [
  {
    slug: 'alpine-meadows', cold: 0.25, theme: 'earth',
    name: 'Alpine Meadows',
    sub: 'snowfields at noon, and the long green hush below',
    scene: 'High Swiss alpine valley at noon in early summer. Distant: jagged snow-capped granite peaks and glaciers under a deep blue sky with large bright cumulus clouds. Mid: forested foothills with dark spruce forest and a few wooden chalets on green slopes. Foreground: a lush meadow embankment with wildflowers, tall grass and a few spruce trees.',
    layers: {
      far: 'the distant snow-capped mountain range and glaciers',
      mid: 'the forested foothills, spruce forest and chalets',
      near: 'the foreground meadow embankment with grass, wildflowers and spruce trees',
    },
    key: 'magenta',
    ambient: [244, 246, 240], light: 1,
  },
  {
    slug: 'amber-dunes', theme: 'earth',
    name: 'Amber Dunes',
    sub: 'the sun lies down in the sand and the balloons go up',
    scene: 'Vast desert at sunset. Sky graded from indigo to magenta to glowing apricot with a few streaky clouds and a handful of distant hot-air balloons. Distant: rose and mauve mesas and buttes. Mid: tall sculpted sand dunes with crisp sunlit ridges and long violet shadows. Foreground: rocky desert edge with saguaro cacti, dry brush and pale sand.',
    layers: {
      far: 'the distant mesas and buttes',
      mid: 'the tall sculpted sand dunes',
      near: 'the foreground rocky desert edge with cacti and dry brush',
    },
    key: 'green',
    ambient: [255, 198, 160], light: 0.85,
  },
  {
    slug: 'christmas-eve', cold: 0.9, theme: 'earth',
    name: 'Christmas Eve',
    sub: 'snow on the rooftops, and every window lit',
    scene: 'Christmas Eve at blue hour after fresh snowfall. Deep indigo sky with the first stars and soft falling snow. Far: snowy alpine ridges under a pale moon. Mid: a small snow-covered village by a frozen river, with a church spire, warm amber windows, strings of lights, a tall decorated tree in the square, and a horse-drawn sleigh with lanterns on the lane. Thick low fog rolls through the valley between the village and the track. Santa\'s sleigh, pulled by reindeer led by Rudolph with his glowing red nose, flies across the sky now and then.',
    layers: {
      far: 'the snowy ridges under the moon',
      mid: 'the lit village, church spire, decorated tree, frozen river and the horse-drawn sleigh',
      near: 'the snowy embankment, garland fence and lanterns, bottom 30% only',
      fog: 'fog-1..2.png: a thick, soft, transparent band of rolling ground fog, densest around 55-75% of the height',
      flyer: 'flyer.png: Santa\'s sleigh and reindeer in silhouette-ish moonlight, facing right, Rudolph leading with a bright red nose, transparent background',
    },
    key: 'magenta',
    ambient: [120, 118, 160], light: 0.3, lamp: 1,
  },
  {
    slug: 'moonlit-pines', cold: 0.85, theme: 'earth',
    name: 'Moonlit Pines',
    sub: 'a cabin light, a lake of stars, the sky gone green',
    scene: 'Northern wilderness at night under a full moon. Starry deep navy sky with the Milky Way and bright green aurora curtains. Distant: dark snowy mountains lit by silver moonlight. Mid: a still lake reflecting the aurora, with a dark pine forest shore and one small log cabin with warm glowing windows. Foreground: tall dark pine trees and snowy undergrowth.',
    layers: {
      far: 'the distant moonlit snowy mountains',
      mid: 'the lake, the pine forest shore and the glowing log cabin',
      near: 'the foreground tall dark pine trees and snowy undergrowth',
    },
    key: 'magenta',
    ambient: [96, 108, 150], light: 0.15, lamp: 1,
  },
  {
    slug: 'blossom-valley', theme: 'earth',
    name: 'Blossom Valley',
    sub: 'morning mist, and petals keeping pace with the train',
    scene: 'Japanese countryside valley on a spring morning. Pastel sky from cornflower blue to blush pink. Distant: soft lavender mountains with a snow-dusted volcanic peak. Mid: layered misty hills with terraced fields, a small pagoda and banks of morning mist. Foreground: rows of cherry blossom trees in full pink bloom with petals drifting, and green grass.',
    layers: {
      far: 'the distant lavender mountains and snow-dusted peak',
      mid: 'the misty hills, terraced fields, pagoda and mist banks',
      near: 'the foreground cherry blossom trees in bloom and the grass beneath them',
    },
    key: 'green',
    ambient: [252, 232, 238], light: 0.9,
  },
  {
    slug: 'cliffside-sea', theme: 'earth',
    name: 'Cliffside Sea',
    sub: 'headlands, gulls, and the bright edge of the water',
    scene: 'Rugged coastline in the afternoon seen from a clifftop railway. Bright sky with towering white cumulus. Distant: open deep-blue sea to the horizon with hazy islands, sea stacks and glittering sunlight on the water. Mid: green headlands with white chalk cliffs and a red and white lighthouse. Foreground: windswept clifftop grass, gorse bushes and grey boulders.',
    layers: {
      far: 'the open sea, distant islands and sea stacks',
      mid: 'the green headlands, chalk cliffs and lighthouse',
      near: 'the foreground clifftop grass, gorse bushes and boulders',
    },
    key: 'magenta',
    ambient: [244, 248, 250], light: 1,
  },
  {
    slug: 'violet-bloom', theme: 'fantasy',
    name: 'Violet Bloom',
    sub: 'two moons, a ringed giant, and gardens that float',
    scene: 'An alien world at dusk, realistic but otherworldly. Magenta and violet sky with a huge ringed gas-giant planet low on the horizon, a small second moon and early stars. Distant: towering violet rock spires. Mid: floating rock islands with waterfalls and glowing teal trees, above a valley of teal mist. Foreground: giant bioluminescent pink mushrooms, glowing crystals and teal alien grass.',
    layers: {
      far: 'the distant violet rock spires',
      mid: 'the floating rock islands with waterfalls, the glowing trees and the teal valley mist',
      near: 'the foreground giant glowing mushrooms, crystals and teal alien grass',
    },
    key: 'green',
    ambient: [200, 160, 220], light: 0.4, lamp: 0.35,
  },
  {
    slug: 'spirit-meadow', theme: 'fantasy',
    name: 'Spirit Meadow',
    sub: 'something enormous and kind walks the far hills',
    scene: 'Lush hand-painted anime-film background art. Endless rolling green hills under towering summer cumulus; a giant gentle translucent forest spirit walking in the far hills; a lone camphor tree, a red-roofed farmhouse, glowing wisps; wind-blown grass and a wooden fence.',
    ambient: [246, 244, 232], light: 1,
  },
  {
    slug: 'titan-plains', cold: 0.3, theme: 'fantasy',
    name: 'Titan Plains',
    sub: 'the mountains are walking, very slowly, with forests on their backs',
    scene: 'Misty steppe at dawn; colossal ancient beings of stone and moss, tall as mountains, walking in the haze; standing stones, a winding river, long-necked herds; dew-covered heather and boulders.',
    ambient: [236, 226, 214], light: 0.7,
  },
  {
    slug: 'drowned-city', cold: 0.2, theme: 'ruin',
    name: 'Drowned City',
    sub: 'the sea came in, and the city stayed',
    scene: 'Post-apocalyptic overcast evening; ruined skyscrapers half-swallowed by the sea; half-submerged buildings and a toppled bridge; shallow water with reeds and rusted debris.',
    ambient: [196, 204, 210], light: 0.45,
  },
  {
    slug: 'ember-wastes', theme: 'ruin',
    name: 'Ember Wastes',
    sub: 'ash falls like snow over the last of the machines',
    scene: 'Apocalyptic volcanic wasteland, burning red-orange sky and falling ash; erupting volcanoes and a colossal derelict war machine; ruined towers and lava rivers; charred trees and embers.',
    ambient: [240, 150, 110], light: 0.6, lamp: 0.2,
  },
  {
    slug: 'lunar-line', cold: 0.5, theme: 'space',
    name: 'Lunar Line',
    sub: 'earthrise over the quiet grey',
    scene: 'Moon surface; black star field with Earth rising; crater-rim mountains; an abandoned lunar base; regolith and boulders.',
    ambient: [200, 206, 220], light: 0.55,
  },
  {
    slug: 'nebula-reach', cold: 0.4, theme: 'space',
    name: 'Nebula Reach',
    sub: 'the rails run out past the last of the light',
    scene: 'Deep space; swirling violet and teal nebula, a ringed gas giant; a drifting icy moon; an asteroid field with glowing ice; tumbling asteroids close by.',
    ambient: [170, 160, 220], light: 0.35, lamp: 0.5,
  },
  {
    slug: 'lantern-woods', cold: 0.35, theme: 'fantasy',
    name: 'Lantern Woods',
    sub: 'lanterns drift between the old trees, and the deer are made of light',
    scene: 'Mystical night; huge pale moon; ancient trees with hundreds of floating paper lanterns and glowing antlered spirit deer; glowing mushrooms and ferns.',
    ambient: [150, 130, 150], light: 0.2, lamp: 0.9,
  },
  {
    slug: 'crystal-tundra', cold: 1, theme: 'space',
    name: 'Crystal Tundra',
    sub: 'twin suns setting over a frozen world',
    scene: 'Alien frozen world at twin-sun twilight under green-violet aurora; towering ice and crystal spires; a frozen lake with stilt-legged creatures; snow and glowing blue crystal shards.',
    ambient: [190, 210, 235], light: 0.5, lamp: 0.2,
  },
];

// Shared assets used by every world and by the transitions.
export const SHARED = {
  'cabin-night': { file: 'cabin-night.png', key: true, prompt: 'Night/lamp-lit edit of cabin.png (ChatGPT).' },
  glass: { file: 'glass.png', key: true, prompt: 'Window-glass detail overlay: water spots, dust, faint seat reflections (ChatGPT).' },
  condensation: { file: 'condensation.png', key: true, prompt: 'Cold-weather condensation overlay on the window glass (ChatGPT).' },
  'glass-wear': { file: 'glass-wear.png', key: true, prompt: 'Surface wear on the glass: hairline scratches, wiper arcs, chips, dust (ChatGPT).' },
  'condensation-heavy': { file: 'condensation-heavy.png', key: true, prompt: 'Dense fog on the lower half of the glass, droplets, drips, finger wipes (ChatGPT).' },
  cabin: {
    file: 'cabin.png',
    prompt:
      'Recreate this vintage train carriage interior at much higher resolution and quality: the same dark green painted wall, ' +
      'the same three rounded chrome-framed windows in the same positions, the same orange fabric seats in the corners, same camera angle. ' +
      'Make the materials crisp and realistic (brushed paint, rivets, worn fabric weave, chrome highlights). ' +
      'Replace EVERYTHING visible through the window glass (all sky, mountains, trees, reflections) with a perfectly flat solid pure green #00FF00, ' +
      'filling each window opening exactly up to the inner edge of its frame. No text.',
    key: 'green',
    reference: 'assets/reference-cabin.png',
    aspect: '16:9',
  },
  tunnel: {
    file: 'tunnel.jpg',
    prompt:
      'Looking straight sideways out of a train window at the curved interior wall of an old railway tunnel, very close. ' +
      'Dark sooty stone and concrete wall, cables and conduits running horizontally along it, faint wet sheen, very dim and moody, ' +
      'lit only faintly. The wall fills the whole image. Seamless horizontal tile: the left and right edges continue into each other. ' + STYLE,
    aspect: '21:9',
  },
  portal: {
    file: 'portal.png',
    prompt:
      'Straight-on side view, very close, of the massive rough stone masonry face of a railway tunnel portal built into a rocky hillside ' +
      'with moss and ivy. The stone face fills the RIGHT half of the image from the top edge to the bottom edge, with a clean vertical left edge. ' +
      'The LEFT half of the image is a perfectly flat solid pure magenta #FF00FF. Daylight. ' + STYLE,
    key: 'magenta',
    aspect: '16:9',
  },
  bridge: { file: 'bridge.png', key: true, prompt: 'Steel truss girders seen from inside a train crossing a high bridge; transparent between members (made with ChatGPT).' },
  'station-earth-back': { file: 'station-earth-back.png', key: true, prompt: 'Station hall beyond the far tracks, slower parallax plane (ChatGPT).' },
  'station-earth-front': { file: 'station-earth-front.png', key: true, prompt: 'Platform beside the train, transparent above, platform-speed plane (ChatGPT).' },
  'station-fantasy-back': { file: 'station-fantasy-back.png', key: true, prompt: 'Station hall beyond the far tracks, slower parallax plane (ChatGPT).' },
  'station-fantasy-front': { file: 'station-fantasy-front.png', key: true, prompt: 'Platform beside the train, transparent above, platform-speed plane (ChatGPT).' },
  'station-ruin-back': { file: 'station-ruin-back.png', key: true, prompt: 'Station hall beyond the far tracks, slower parallax plane (ChatGPT).' },
  'station-ruin-front': { file: 'station-ruin-front.png', key: true, prompt: 'Platform beside the train, transparent above, platform-speed plane (ChatGPT).' },
  'station-space-back': { file: 'station-space-back.png', key: true, prompt: 'Station hall beyond the far tracks, slower parallax plane (ChatGPT).' },
  'station-space-front': { file: 'station-space-front.png', key: true, prompt: 'Platform beside the train, transparent above, platform-speed plane (ChatGPT).' },
  'station-earth': { file: 'station-earth.png', prompt: 'Old countryside stone-and-iron station platform, seen straight out of a stopped train window.' },
  'station-fantasy': { file: 'station-fantasy.png', prompt: 'Hand-painted fantasy wooden station under a giant tree with lanterns and gentle spirits.' },
  'station-ruin': { file: 'station-ruin.png', prompt: 'Derelict overgrown post-apocalyptic station platform.' },
  'station-space': { file: 'station-space.png', prompt: 'Weathered orbital station platform with a window wall onto a planet.' },
};

// Engine constants per layer (screen px/s at 1000px width at cruising speed, and
// how strongly each layer follows vertical camera motion).
export const LAYERS = ['sky', 'far', 'mid', 'near'];
// Roughly 1/distance: the far range barely creeps, the embankment rushes past.
export const SPEED = { sky: 0.5, far: 2.4, mid: 16.5, near: 630 };
export const DEPTH = { sky: 0.04, far: 0.15, mid: 0.42, near: 1 };

// Tunnel interiors (assets/tunnels/<kind>/1.png, 2.png). `themes` are the worlds
// a tunnel suits ('cold' = snowy/icy worlds); `tint` is the light it casts into
// the carriage and `dark` how dim the carriage gets inside it.
export const INTERIORS = {
  graffiti: { themes: ['earth', 'ruin', 'space'], tint: [195, 215, 255], dark: 0.75 },
  cave: { themes: ['earth', 'fantasy', 'ruin'], tint: [255, 185, 115], dark: 0.85 },
  aquarium: { themes: ['fantasy', 'earth'], tint: [80, 170, 255], dark: 0.5 },
  ice: { themes: ['cold'], tint: [150, 215, 255], dark: 0.55 },
  brick: { themes: ['earth'], tint: [255, 175, 100], dark: 0.8 },
  lava: { themes: ['ruin'], tint: [255, 110, 50], dark: 0.7 },
  crystal: { themes: ['space', 'fantasy'], tint: [175, 140, 255], dark: 0.6 },
};
