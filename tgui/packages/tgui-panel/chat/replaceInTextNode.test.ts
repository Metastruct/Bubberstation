import { describe, expect, it } from 'bun:test';

import { getSocialEmbed } from './replaceInTextNode';

describe('getSocialEmbed', () => {
  it('rewrites youtube watch links', () => {
    expect(getSocialEmbed('https://www.youtube.com/watch?v=dQw4w9WgXcQ')).toEqual({
      service: 'youtube',
      url: 'https://www.youtube.com/embed/dQw4w9WgXcQ',
    });
  });

  it('rewrites youtube watch links with extra params', () => {
    expect(getSocialEmbed('https://youtube.com/watch?v=dQw4w9WgXcQ&t=42')?.url).toBe(
      'https://www.youtube.com/embed/dQw4w9WgXcQ',
    );
  });

  it('rewrites youtu.be links', () => {
    expect(getSocialEmbed('https://youtu.be/dQw4w9WgXcQ')?.url).toBe(
      'https://www.youtube.com/embed/dQw4w9WgXcQ',
    );
  });

  it('rewrites youtube shorts links', () => {
    expect(getSocialEmbed('https://www.youtube.com/shorts/abcdefghijk/')?.url).toBe(
      'https://www.youtube.com/embed/abcdefghijk',
    );
  });

  it('rewrites scheme-less www links', () => {
    expect(getSocialEmbed('www.youtube.com/watch?v=dQw4w9WgXcQ')?.url).toBe(
      'https://www.youtube.com/embed/dQw4w9WgXcQ',
    );
  });

  it('rewrites x status links', () => {
    expect(getSocialEmbed('https://x.com/someone/status/1234567890123456789')).toEqual({
      service: 'twitter',
      url: 'https://platform.twitter.com/embed/Tweet.html?id=1234567890123456789',
    });
  });

  it('rewrites twitter status links', () => {
    expect(getSocialEmbed('https://twitter.com/user/status/987654321')?.url).toBe(
      'https://platform.twitter.com/embed/Tweet.html?id=987654321',
    );
  });

  it('rewrites instagram post links', () => {
    expect(getSocialEmbed('https://www.instagram.com/p/AbCdEfGhIjK/')).toEqual({
      service: 'instagram',
      url: 'https://www.instagram.com/p/AbCdEfGhIjK/embed/',
    });
  });

  it('rewrites instagram reel links', () => {
    expect(getSocialEmbed('https://instagram.com/reel/AbCdEfGhIjK')?.url).toBe(
      'https://www.instagram.com/reel/AbCdEfGhIjK/embed/',
    );
  });

  it('rewrites tiktok video links', () => {
    expect(getSocialEmbed('https://www.tiktok.com/@user/video/7123456789012345678')).toEqual({
      service: 'tiktok',
      url: 'https://www.tiktok.com/embed/v2/7123456789012345678',
    });
  });

  it('ignores links that are not embeddable', () => {
    expect(getSocialEmbed('https://example.com/photo.png')).toBeNull();
    expect(getSocialEmbed('https://x.com/someone')).toBeNull();
    expect(getSocialEmbed('https://notyoutube.com/watch?v=abcdefghijk')).toBeNull();
    expect(getSocialEmbed('https://www.instagram.com/someone/')).toBeNull();
  });
});