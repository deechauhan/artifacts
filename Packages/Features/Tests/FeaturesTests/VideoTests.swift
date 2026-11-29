import Foundation
import Model
import Testing
@testable import Features

/// Videos in photo memories (#299): their words, and what Settings says they take.
struct VideoTests {
    @Test func durationsReadLikeAClock() {
        #expect(VideoText.duration(12.4) == "0:12")
        #expect(VideoText.duration(65) == "1:05")
        #expect(VideoText.duration(3723) == "1:02:03")
    }

    @Test func aVideoIsLabelledWithItsLength() {
        #expect(VideoText.label(duration: 12, takenAt: nil) == "Video, 0:12")
        #expect(VideoText.label(duration: nil, takenAt: nil) == "Video")
    }

    @Test func anEntryCountsItsPhotosAndVideos() {
        #expect(VideoText.count(photos: 1, videos: 0) == "1 photo")
        #expect(VideoText.count(photos: 3, videos: 1) == "3 photos, 1 video")
        #expect(VideoText.count(photos: 0, videos: 2) == "2 videos")
    }

    @Test func storageSaysPhotosVideosAndSpace() {
        let summary = StorageUse.summary(photos: 12, videos: 2, bytes: 145_000_000)
        #expect(summary.hasPrefix("12 photos, 2 videos · "))
        #expect(StorageUse.summary(photos: 1, videos: 0, bytes: 0).hasPrefix("1 photo · "))
        #expect(StorageUse.summary(photos: 0, videos: 1, bytes: 0).hasPrefix("0 photos, 1 video · "))
    }

    /// A photo says it's a video by its length, so lists never load a video to know.
    @Test func aPhotoIsAVideoWhenItHasALength() {
        let photo = Photo()
        #expect(photo.isVideo == false)
        photo.videoDuration = 3
        #expect(photo.isVideo)
    }
}
