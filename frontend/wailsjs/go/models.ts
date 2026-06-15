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

