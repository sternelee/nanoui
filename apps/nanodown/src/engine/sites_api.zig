//! The site readers, gathered where `sites.zig` dispatches to them. Each
//! family lives in a module of its own, so no file carries every service:
//!
//! - `sites_video.zig`   PeerTube, Dailymotion, Streamable, Twitch, Kick
//! - `sites_cobalt.zig`  Loom, Newgrounds, VK, OK.ru, Rutube, Snapchat
//! - `sites_posts.zig`   YouTube, Facebook, X, TikTok, Pinterest, Tumblr,
//!                       Reddit, Bluesky, Instagram
//! - `sites_audio.zig`   Mixcloud
//! - `sites_shared.zig`  the credential, the one-file append, URL helpers
const std = @import("std");
const media = @import("../model/media.zig");

const video = @import("sites_video.zig");
const cobalt = @import("sites_cobalt.zig");
const posts = @import("sites_posts.zig");
const audio = @import("sites_audio.zig");

pub const peertube = video.peertube;
pub const dailymotion = video.dailymotion;
pub const dailymotionId = video.dailymotionId;
pub const streamable = video.streamable;
pub const twitch = video.twitch;
pub const kick = video.kick;

pub const loom = cobalt.loom;
pub const loomId = cobalt.loomId;
pub const newgrounds = cobalt.newgrounds;
pub const ngId = cobalt.ngId;
pub const vk = cobalt.vk;
pub const vkIds = cobalt.vkIds;
pub const ok = cobalt.ok;
pub const okBestMp4 = cobalt.okBestMp4;
pub const okHeightFromName = cobalt.okHeightFromName;
pub const rutube = cobalt.rutube;
pub const rutubeId = cobalt.rutubeId;
pub const snapchat = cobalt.snapchat;

pub const youtubeId = posts.youtubeId;
pub const youtubePlayer = posts.youtubePlayer;
pub const facebook = posts.facebook;
pub const xPost = posts.xPost;
pub const xStatusId = posts.xStatusId;
pub const tiktok = posts.tiktok;
pub const tiktokPlayAddr = posts.tiktokPlayAddr;
pub const tiktokPostId = posts.tiktokPostId;
pub const pinterest = posts.pinterest;
pub const tumblr = posts.tumblr;
pub const tumblrId = posts.tumblrId;
pub const reddit = posts.reddit;
pub const redditId = posts.redditId;
pub const redditParts = posts.redditParts;
pub const bluesky = posts.bluesky;
pub const bskyIds = posts.bskyIds;
pub const instagram = posts.instagram;

pub const mixcloud = audio.mixcloud;
pub const decodeMixcloud = audio.decodeMixcloud;

comptime {
    // A reader that loses its dispatch would be dead code the compiler keeps
    // and no page ever reaches: name them all here.
    _ = media;
}
