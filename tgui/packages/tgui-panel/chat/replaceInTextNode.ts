/**
 * @file
 * @copyright 2020 Aleksej Komarov
 * @license MIT
 */

type NodeCreator = (text: string) => Node;

type ReplaceInTextNodeParams = {
  node: Node;
  regex: RegExp;
  createNode: NodeCreator;
  captureAdjust?: (str: string) => string;
};

type HighlightNodeFilter = (node: Text) => boolean;

/**
 * Replaces text matching a regular expression with a custom node.
 */
function regexParseNode(params: ReplaceInTextNodeParams): {
  nodes: Node[];
  n: number;
} {
  const { node, regex, createNode, captureAdjust } = params;
  const text = node.textContent;

  if (!text || !regex) {
    return { nodes: [], n: 0 };
  }

  const nodes: Node[] = [];
  const textLength = text.length;
  let fragment: Node | undefined;
  let count = 0;
  let lastIndex = 0;
  let match: RegExpExecArray | null;
  let n = 0;
  let new_node: Node;

  while (true) {
    match = regex.exec(text);
    if (!match) break;
    n += 1;
    // Safety check to prevent permanent client crashing
    if (++count > 9999) {
      return { nodes: [], n: 0 };
    }
    // Lazy init fragment
    if (!fragment) {
      fragment = document.createDocumentFragment();
    }

    const matchText = captureAdjust ? captureAdjust(match[0]) : match[0];
    const matchLength = matchText.length;
    // If matchText is set to be a substring nested within the original
    // matched text make sure to properly offset the index
    const matchIndex = match.index + match[0].indexOf(matchText);
    // Insert previous unmatched chunk
    if (lastIndex < matchIndex) {
      new_node = document.createTextNode(text.substring(lastIndex, matchIndex));
      nodes.push(new_node);
      fragment.appendChild(new_node);
    }
    lastIndex = matchIndex + matchLength;
    // Create a wrapper node
    new_node = createNode(matchText);
    nodes.push(new_node);
    fragment.appendChild(new_node);
  }
  if (fragment) {
    // Insert the remaining unmatched chunk
    if (lastIndex < textLength) {
      new_node = document.createTextNode(text.substring(lastIndex, textLength));
      nodes.push(new_node);
      fragment.appendChild(new_node);
    }
    // Commit the fragment
    node.parentNode?.replaceChild(fragment, node);
  }

  return {
    nodes: nodes,
    n: n,
  };
}

/**
 * Replace text of a node with custom nodes if they match
 * a regex expression or are in a word list
 */
export const replaceInTextNode =
  (regex: RegExp, words: string[] | null, createNode: NodeCreator) =>
  (node: Node) => {
    let nodes;
    let result;
    let n = 0;

    if (regex) {
      result = regexParseNode({
        node: node,
        regex: regex,
        createNode: createNode,
      });
      nodes = result.nodes;
      n += result.n;
    }

    if (words) {
      let i = 0;
      let wordRegexStr = '(';
      for (const word of words) {
        // Capture if the word is at the beginning, end, middle,
        // or by itself in a message
        wordRegexStr += `^${word}\\s\\W|\\s\\W${word}\\s\\W|\\s\\W${word}$|^${word}\\s\\W$`;
        // Make sure the last character for the expression is NOT '|'
        if (++i !== words.length) {
          wordRegexStr += '|';
        }
      }
      wordRegexStr += ')';
      const wordRegex = new RegExp(wordRegexStr, 'gi');
      if (regex && nodes) {
        for (const a_node of nodes) {
          result = regexParseNode({
            node: a_node,
            regex: wordRegex,
            createNode: createNode,
            captureAdjust: (str) => str.replace(/^\W|\W$/g, ''),
          });
          n += result.n;
        }
      } else {
        result = regexParseNode({
          node: node,
          regex: wordRegex,
          createNode: createNode,
          captureAdjust: (str) => str.replace(/^\W|\W$/g, ''),
        });
        n += result.n;
      }
    }
    return n;
  };

// Highlight
// --------------------------------------------------------

/**
 * Default highlight node.
 */
function createHighlightNode(text: string): Node {
  const node = document.createElement('span');
  node.setAttribute('style', 'background-color:#fd4;color:#000');
  node.textContent = text;
  return node;
}

/**
 * Highlights the text in the node based on the provided regular expression.
 */
export function highlightNode(
  /** Node which you want to process */
  node: Node,
  /** Regular expression to highlight */
  regex: RegExp,
  /** List of words to highlight */
  words: string[],
  createNode: NodeCreator = createHighlightNode,
  filter: HighlightNodeFilter = () => true,
): number {
  if (!createNode) {
    createNode = createHighlightNode;
  }
  let n = 0;
  const childNodes = node.childNodes;
  for (let i = 0; i < childNodes.length; i++) {
    const node = childNodes[i];
    // Is a text node
    if (node.nodeType === 3 && filter(node as Text)) {
      n += replaceInTextNode(regex, words, createNode)(node);
    } else {
      n += highlightNode(node, regex, words, createNode, filter);
    }
  }
  return n;
}

// Linkify
// --------------------------------------------------------

const URL_REGEX =
  /(?:(?:https?:\/\/)|(?:www\.))(?:[^ ]*?\.[^ ]*?)+[-A-Za-z0-9+&@#/%?=~_|$!:,.;(){}]+/gi;

// META EDIT - ADDITION - START - CHAT_MEDIA_EMBED
type MediaKind = 'image' | 'video' | 'audio';

const MEDIA_KIND_ORDER: MediaKind[] = ['image', 'video', 'audio'];

const MEDIA_EXT_REGEXES: Record<MediaKind, RegExp> = {
  image: /\.(png|jpe?g|gif|webp|bmp|svg)(\?\S*)?$/i,
  video: /\.(mp4|webm|ogv|mov|m4v)(\?\S*)?$/i,
  audio: /\.(mp3|ogg|oga|wav|flac|m4a|opus)(\?\S*)?$/i,
};

/**
 * Determines which kind of media a link points to from its file
 * extension, ignoring any fragment anchor ("a.png#t=10" still counts
 * as an image). Returns null when the link does not look like media.
 */
function getMediaKind(url: string): MediaKind | null {
  const path = url.split('#')[0];
  for (const kind of MEDIA_KIND_ORDER) {
    if (MEDIA_EXT_REGEXES[kind].test(path)) {
      return kind;
    }
  }
  return null;
}
// META EDIT - ADDITION - END

// META EDIT - ADDITION - START - CHAT_SOCIAL_EMBED
type SocialService = 'youtube' | 'twitter' | 'instagram' | 'tiktok';

type SocialEmbed = {
  service: SocialService;
  url: string;
};

/**
 * Rewrites a recognized social link to the provider's own iframe-able
 * embed endpoint, or returns null when the link is not one we know.
 * Only provider-owned endpoints are ever embedded.
 */
export function getSocialEmbed(url: string): SocialEmbed | null {
  const parsed = parseLinkUrl(url);
  if (!parsed) {
    return null;
  }
  return (
    youtubeEmbed(parsed) ??
    tweetEmbed(parsed) ??
    instagramEmbed(parsed) ??
    tiktokEmbed(parsed)
  );
}

/** The linkifier also matches scheme-less "www." links, so retry those. */
function parseLinkUrl(url: string): URL | null {
  try {
    return new URL(url);
  } catch {
    try {
      return new URL(`https://${url}`);
    } catch {
      return null;
    }
  }
}

function youtubeEmbed(parsed: URL): SocialEmbed | null {
  const host = parsed.hostname;
  if (
    host !== 'youtu.be' &&
    ![
      'youtube.com',
      'www.youtube.com',
      'm.youtube.com',
      'music.youtube.com',
    ].includes(host)
  ) {
    return null;
  }

  const watchId = parsed.searchParams.get('v');
  if (watchId) {
    return {
      service: 'youtube',
      url: `https://www.youtube.com/embed/${encodeURIComponent(watchId)}`,
    };
  }

  const pathId = /^\/(?:shorts|embed|live)\/([\w-]{11})(?:[/?]|$)/.exec(
    parsed.pathname,
  );
  if (pathId) {
    return {
      service: 'youtube',
      url: `https://www.youtube.com/embed/${pathId[1]}`,
    };
  }

  if (host === 'youtu.be') {
    const shortId = /^\/([\w-]{11})(?:[/?]|$)/.exec(parsed.pathname);
    if (shortId) {
      return {
        service: 'youtube',
        url: `https://www.youtube.com/embed/${shortId[1]}`,
      };
    }
  }

  return null;
}

function tweetEmbed(parsed: URL): SocialEmbed | null {
  const host = parsed.hostname;
  if (
    ![
      'twitter.com',
      'www.twitter.com',
      'mobile.twitter.com',
      'x.com',
      'www.x.com',
      'mobile.x.com',
    ].includes(host)
  ) {
    return null;
  }

  const statusId = /\/status\/(\d+)/.exec(parsed.pathname);
  if (!statusId) {
    return null;
  }

  return {
    service: 'twitter',
    url: `https://platform.twitter.com/embed/Tweet.html?id=${statusId[1]}`,
  };
}

function instagramEmbed(parsed: URL): SocialEmbed | null {
  const host = parsed.hostname;
  if (
    !['instagram.com', 'www.instagram.com', 'lm.instagram.com'].includes(host)
  ) {
    return null;
  }

  const post = /^\/(p|reel)\/([\w-]+)(?:[/?]|$)/.exec(parsed.pathname);
  if (!post) {
    return null;
  }

  return {
    service: 'instagram',
    url: `https://www.instagram.com/${post[1]}/${post[2]}/embed/`,
  };
}

function tiktokEmbed(parsed: URL): SocialEmbed | null {
  const host = parsed.hostname;
  if (!['tiktok.com', 'www.tiktok.com', 'vm.tiktok.com'].includes(host)) {
    return null;
  }

  const videoId = /^\/@[\w.-]+\/(?:video|photo)\/(\d+)(?:[/?]|$)/.exec(
    parsed.pathname,
  );
  if (!videoId) {
    return null;
  }

  return {
    service: 'tiktok',
    url: `https://www.tiktok.com/embed/v2/${videoId[1]}`,
  };
}

/**
 * Renders a social embed in an iframe. There is no reliable
 * cross-origin failure signal for iframes, so the frame is shown as
 * it loads.
 */
function loadSocialEmbed(frame: HTMLDivElement, embed: SocialEmbed) {
  const iframe = document.createElement('iframe');
  iframe.src = embed.url;
  iframe.setAttribute('scrolling', 'no');
  iframe.className = `chat_embed_${embed.service}`;
  iframe.allow = 'fullscreen; encrypted-media; picture-in-picture; web-share';
  frame.appendChild(iframe);
}
// META EDIT - ADDITION - END

/**
 * Highlights the text in the node based on the provided regular expression.
 */
export function linkifyNode(node: Node): number {
  let n = 0;
  const childNodes = node.childNodes;
  for (let i = 0; i < childNodes.length; i++) {
    const node = childNodes[i];
    const tag = String(node.nodeName).toLowerCase();
    // Is a text node
    if (node.nodeType === 3) {
      n += linkifyTextNode(node);
    } else if (tag !== 'a') {
      n += linkifyNode(node);
    }
  }
  return n;
}

// META EDIT - ADDITION - START - CHAT_MEDIA_EMBED
/**
 * Toggles the inline embed of a link, loading it on first expand so
 * it is never fetched until the user opts in. Recognized social links
 * embed the provider's own player in an iframe; every other link tries
 * the kind guessed from the URL first, with the other kinds following
 * on failure.
 */
function toggleMediaEmbed(
  url: string,
  btn: HTMLButtonElement,
  frame: HTMLDivElement,
) {
  const expanded = frame.classList.toggle('chat_embed_frame--expanded');
  if (expanded) {
    if (!frame.firstChild) {
      const socialEmbed = getSocialEmbed(url);
      if (socialEmbed) {
        loadSocialEmbed(frame, socialEmbed);
      } else {
        loadMedia(frame, url, getMediaKind(url) ?? 'image');
      }
    }
  } else {
    frame.querySelectorAll('video, audio').forEach((media) => {
      (media as HTMLMediaElement).pause();
    });
    frame.querySelectorAll('iframe').forEach((iframe) => {
      iframe.remove();
    });
  }
  btn.textContent = expanded ? '▾' : '▸';
  btn.title = expanded ? 'Collapse media' : 'Expand media';
}

/**
 * Tries to embed `url` as `kind`, falling back to the other media
 * kinds when it fails to load. A kind that fails is removed again,
 * and when all kinds fail an error state is shown.
 */
function loadMedia(frame: HTMLDivElement, url: string, kind: MediaKind) {
  const queue: MediaKind[] = [
    kind,
    ...MEDIA_KIND_ORDER.filter((other) => other !== kind),
  ];

  const tryKind = () => {
    const current = queue.shift();
    if (!current) {
      frame.classList.add('chat_embed_frame--error');
      frame.textContent = 'Failed to load media';
    } else {
      let element: HTMLImageElement | HTMLVideoElement | HTMLAudioElement;
      if (current === 'image') {
        const img = document.createElement('img');
        img.referrerPolicy = 'no-referrer';
        img.addEventListener(
          'error',
          () => {
            img.remove();
            tryKind();
          },
          { once: true },
        );
        img.src = url;
        element = img;
      } else {
        const media = document.createElement(current);
        media.setAttribute('referrerpolicy', 'no-referrer');
        media.controls = true;
        media.preload = 'metadata';
        media.addEventListener(
          'error',
          () => {
            media.remove();
            tryKind();
          },
          { once: true },
        );
        media.src = url;
        element = media;
      }
      frame.appendChild(element);
    }
  };

  tryKind();
}
// META EDIT - ADDITION - END

// META EDIT - CHANGE - START - CHAT_MEDIA_EMBED
// ORIGINAL:
// const linkifyTextNode = replaceInTextNode(URL_REGEX, null, (text) => {
//   const node = document.createElement('a');
//   node.href = text;
//   node.textContent = text;
//   return node;
// });
function createLinkNode(text: string): Node {
  const linkNode = document.createElement('a');
  linkNode.href = text;
  linkNode.textContent = text;

  const fragment = document.createDocumentFragment();
  fragment.appendChild(linkNode);

  const btn = document.createElement('button');
  btn.type = 'button';
  btn.className = 'chat_embed_btn';
  btn.textContent = '▸';
  btn.title = 'Expand media';
  fragment.appendChild(btn);

  const frame = document.createElement('div');
  frame.className = 'chat_embed_frame';
  fragment.appendChild(frame);

  btn.addEventListener('click', () => toggleMediaEmbed(text, btn, frame));

  return fragment;
}

const linkifyTextNode = replaceInTextNode(URL_REGEX, null, createLinkNode);
// META EDIT - CHANGE - END
