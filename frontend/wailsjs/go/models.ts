export namespace downloader {
	
	export class VideoQualityOption {
	    formatId: string;
	    quality: string;
	    sizeMb: number;
	    extension: string;
	    resolution: string;
	    fps: number;
	    isAudioOnly: boolean;
	
	    static createFrom(source: any = {}) {
	        return new VideoQualityOption(source);
	    }
	
	    constructor(source: any = {}) {
	        if ('string' === typeof source) source = JSON.parse(source);
	        this.formatId = source["formatId"];
	        this.quality = source["quality"];
	        this.sizeMb = source["sizeMb"];
	        this.extension = source["extension"];
	        this.resolution = source["resolution"];
	        this.fps = source["fps"];
	        this.isAudioOnly = source["isAudioOnly"];
	    }
	}
	export class VideoInfo {
	    title: string;
	    thumbnail: string;
	    duration: number;
	    options: VideoQualityOption[];
	    isVideoSite: boolean;
	
	    static createFrom(source: any = {}) {
	        return new VideoInfo(source);
	    }
	
	    constructor(source: any = {}) {
	        if ('string' === typeof source) source = JSON.parse(source);
	        this.title = source["title"];
	        this.thumbnail = source["thumbnail"];
	        this.duration = source["duration"];
	        this.options = this.convertValues(source["options"], VideoQualityOption);
	        this.isVideoSite = source["isVideoSite"];
	    }
	
		convertValues(a: any, classs: any, asMap: boolean = false): any {
		    if (!a) {
		        return a;
		    }
		    if (a.slice && a.map) {
		        return (a as any[]).map(elem => this.convertValues(elem, classs));
		    } else if ("object" === typeof a) {
		        if (asMap) {
		            for (const key of Object.keys(a)) {
		                a[key] = new classs(a[key]);
		            }
		            return a;
		        }
		        return new classs(a);
		    }
		    return a;
		}
	}

}

export namespace main {
	
	export class DownloadInfo {
	    id: string;
	    filename: string;
	    url: string;
	    received: number;
	    total: number;
	    speed: number;
	    status: string;
	    addedAt: number;
	    error?: string;
	
	    static createFrom(source: any = {}) {
	        return new DownloadInfo(source);
	    }
	
	    constructor(source: any = {}) {
	        if ('string' === typeof source) source = JSON.parse(source);
	        this.id = source["id"];
	        this.filename = source["filename"];
	        this.url = source["url"];
	        this.received = source["received"];
	        this.total = source["total"];
	        this.speed = source["speed"];
	        this.status = source["status"];
	        this.addedAt = source["addedAt"];
	        this.error = source["error"];
	    }
	}
	export class HistoryItem {
	    id: string;
	    url: string;
	    filename: string;
	    status: string;
	    totalBytes: number;
	    error?: string;
	    addedAt: number;
	    completedAt: number;
	
	    static createFrom(source: any = {}) {
	        return new HistoryItem(source);
	    }
	
	    constructor(source: any = {}) {
	        if ('string' === typeof source) source = JSON.parse(source);
	        this.id = source["id"];
	        this.url = source["url"];
	        this.filename = source["filename"];
	        this.status = source["status"];
	        this.totalBytes = source["totalBytes"];
	        this.error = source["error"];
	        this.addedAt = source["addedAt"];
	        this.completedAt = source["completedAt"];
	    }
	}

}

