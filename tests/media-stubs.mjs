// Simulate only HarmonyOS SDK boundaries. No network, paid credentials, camera, or user files.
import { readFileSync, readdirSync, openSync, closeSync, writeSync, readSync, fstatSync, unlinkSync, writeFileSync } from 'node:fs';
import { resolve, dirname, basename } from 'node:path';

export function mediaKit(state, fs) {
  const media = state.media = {
    album:[], docs:[], pool:[], camera:false, paste:false, opened:[], removed:[], pixels:[], packed:[], decoded:[], pdf:[],
    ocr:[], pwd:'', pasteReads:0, pageCalls:[], closed:0, released:0, releasedPages:0, releasedDocs:0,
    width:1200, height:900, orientation:'1', cameraContent:'snap'
  };
  const local = path => {
    if (dirname(resolve(path)) !== resolve(state.folder)) throw new Error('Unexpected test file path');
    return path;
  };
  Object.assign(fs, {
    listFileSync: dir => dir===state.folder ? readdirSync(dir) : [],
    async open(path,mode) {
      local(path);
      const fd = openSync(path,mode & fs.OpenMode.WRITE_ONLY ? 'w' : 'r');
      media.opened.push(path);
      return { get name(){if(media.noName)throw Error('not available');return media.displayName??basename(path)}, fd };
    },
    async stat(fd) { return media.noStat?{size:0}:fstatSync(fd); },
    async read(fd,buffer) {
      const size = Math.min(media.readCap??Infinity,buffer.byteLength);
      return readSync(fd,new Uint8Array(buffer),0,size,null);
    },
    async write(fd,buffer) {
      if (media.failWrite) throw new Error('native path hidden');
      return writeSync(fd,new Uint8Array(buffer),0,Math.min(media.writeCap??Infinity,buffer.byteLength));
    },
    async unlink(path) { media.removed.push(path); unlinkSync(local(path)); },
    async close(handle) { closeSync(handle.fd); media.closed++; if(media.closeFail)throw new Error('close failed'); }
  });
  class PixelMap {
    constructor(size, label) {
      this.size={...size}; this.label=label; this.transforms=[]; this.released=false;
      media.pixels.push(this);
    }
    async getImageInfo(){return {size:this.size}}
    async flip(h,v){this.transforms.push(['flip',h,v]);}
    async rotate(n){this.transforms.push(['rotate',n]);if (n!==180) this.size={width:this.size.height,height:this.size.width};}
    async crop(r){this.transforms.push(['crop',r]);this.size={...r.size};}
    async release(){this.released=true;media.released++;}
  }
  class PdfDocument {
    loadDocument(path,password) {
      media.pdf.push(path);
      if (media.invalid) return 2;
      if (media.pwd && media.pwd !== password) return 3;
      if (!readFileSync(local(path)).length) return 1;
      return 0;
    }
    getPageCount(){return media.pages?.length??1}
    isEncrypted(){return !!media.encrypted || !!media.pwd}
    getRootBookmarks(){return (media.bookmarks??[]).map(([title,page])=>({
      getDestInfo:()=>({pageIndex:page-1}),getBookmarkInfo:()=>({title}),getChildren:()=>[]
    }))}
    getPage(i) {
      media.pageCalls.push(i+1);
      if (i===media.badPage) throw new Error('private-path');
      return {
        getWidth:()=>600,getHeight:()=>800,
        getAnnotations:()=>[],
        getGraphicsObjects:()=> (media.objects?.[i]??[1]).map(type=>({type})),
        getTextContent:()=>media.pages?.[i]??'An example page with enough text.',
        getAreaPixelMap:(matrix,w,h)=>new PixelMap({width:w,height:h},'sheet'+(i+1)),
        release:()=>{media.releasedPages++}
      };
    }
    releaseDocument(){media.releasedDocs++;}
  }
  const image={
    PropertyKey:{ORIENTATION:'orientation'},PixelMapFormat:{RGBA_8888:1},
    createImageSource(buffer) {
      const label=Buffer.from(buffer).toString('utf8').slice(0,36);
      return {
        getImageInfo:async()=>({size:{width:media.width,height:media.height}}),
        getImageProperty:async()=>media.orientation,
        createPixelMap:async options=>{
          media.decoded.push(options);
          if(media.nativeOnly && options.desiredPixelFormat) throw Error('format unsupported');
          return new PixelMap(options.desiredSize,label);
        },
        release:async()=>{}
      };
    },
    createImagePacker:()=>({
      async packing(p,options) { media.legacy=true;return this.packToData(p,options); },
      async packToData(p,options) {
        media.packed.push(options);
        if(media.packFail) throw new Error('image failed');
        if(media.renderJpegs?.[p.label]){
          const frame=media.renderJpegs[p.label];
          return frame.buffer.slice(frame.byteOffset,frame.byteOffset+frame.byteLength);
        }
        return new TextEncoder().encode('JPEG '+p.label+' '+JSON.stringify(p.transforms)).buffer;
      },async release(){}
    })
  };
  return {
    image,
    textRecognition:{recognizeText:async({pixelMap})=>{
      media.ocr.push(pixelMap.label);
      if (media.ocrFail) throw new Error('unavailable');
      return {value:media.ocrText??'本机识别的文字'};
    }},
    pdfService:{PdfDocument,PdfMatrix:class{},GraphicsObjectType:{OBJECT_TEXT:1,OBJECT_IMAGE:3,OBJECT_PATH:2,OBJECT_SHADING:4,OBJECT_FORM:5},ParseResult:{PARSE_SUCCESS:0,PARSE_ERROR_PASSWORD:3}},
    picker:{DocumentSelectOptions:class{},DocumentViewPicker:class {async select(opts){media.lastDoc=opts;return media.docs;}}},
    photoAccessHelper:{PhotoSelectOptions:class{},PhotoViewMIMETypes:{IMAGE_TYPE:1},PhotoViewPicker:class {
      async select(opts){media.lastAlbum=opts;return {photoUris:media.album};}
    }},
    camera:{CameraPosition:{CAMERA_POSITION_BACK:1}},
    fileUri:{FileUri:class{constructor(path){this.name=basename(local(path))}},getUriFromPath:path=>local(path)},
    cameraPicker:{PickerMediaType:{PHOTO:1},async pick(ctx,types,opts){
      if(!media.camera) return {resultCode:-1};
      writeFileSync(local(opts.saveUri),media.cameraContent);return {resultCode:0,resultUri:opts.saveUri};
    }},
    pasteboard:{getSystemPasteboard:()=>({async getData(){media.pasteReads++;if(media.pasteFail)throw new Error('permission denied');return {
      getPrimaryPixelMap:()=>media.paste?new PixelMap({width:300,height:600},'pasted'):undefined
    };}})}
  };
}
