import Foundation

/// 与 Android 网页版完全一致的页面注入脚本
enum JSConstants {
    static let mobileUA = "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Mobile Safari/537.36"
    static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"

    static let jsHasVideo = #"""
    (function(){
      var vs=document.querySelectorAll('video');
      for(var i=0;i<vs.length;i++){
        var v=vs[i], s=v.currentSrc||v.src||'';
        if(s.indexOf('http')===0) return '1';
      }
      return '0';
    })()
    """#

    static let jsAutoPlay = #"""
    (function(){
      var vs=document.querySelectorAll('video');
      for(var i=0;i<vs.length;i++){
        try{ var p=vs[i].play(); if(p&&p.catch)p.catch(function(){}); }catch(e){}
      }
    })()
    """#

    static let jsPlayingInfo = #"""
    (function(){
      var vs=document.querySelectorAll('video'), vh=window.innerHeight||800;
      var best=null, bs=-1;
      for(var i=0;i<vs.length;i++){
        var v=vs[i], r=v.getBoundingClientRect();
        var s=v.currentSrc||v.src||'';
        if(s.indexOf('http')!==0) continue;
        if(r.bottom<0 || r.top>vh) continue;
        var area=Math.max(0,r.width)*Math.max(0,r.height);
        var sc=area + Math.max(0, vh-Math.abs(r.top))*400;
        if(sc>bs){ bs=sc; best=v; }
      }
      if(!best) return '';
      var s=best.currentSrc||best.src||'';
      var d=best.duration; if(!isFinite(d)) d=0;
      return s+'|'+Math.round(d*1000)+'|'+(best.videoWidth||0)+'|'+(best.videoHeight||0);
    })()
    """#

    static let jsCheckCaptcha = #"""
    (function(){
      var w=['请完成下列验证','按住左边','向右滑动','安全验证','滑块','captcha','verify'];
      var all=document.querySelectorAll('div,span,p');
      for(var i=0;i<all.length;i++){
        try{
          var t=all[i].innerText||'';
          if(t.length>60) continue;
          for(var j=0;j<w.length;j++) if(t.indexOf(w[j])>=0) return '1';
        }catch(e){}
      }
      return '0';
    })()
    """#

    /// 尽早 Hook XHR/fetch/SSR，只认目标视频 ID 对应的 aweme
    static let hookFetchJS = #"""
    (function(){
      if(window.__dyHooked){ if(window.__dyScanNow) window.__dyScanNow(); return; }
      window.__dyHooked=true;
      window.__dyCleanUrl='';
      var target = window.__dyTargetId || '';

      function urlFrom(p, noWM){
        if(!p) return '';
        var list = (p.url_list && p.url_list.length) ? p.url_list : (typeof p==='string'?[p]:[]);
        for(var i=0;i<list.length;i++){
          var u=list[i];
          if(typeof u==='string' && u.indexOf('http')===0)
            return noWM ? u.replace(/playwm/g,'play') : u;
        }
        return '';
      }
      function addrOf(aweme){
        if(!aweme || typeof aweme!=='object') return '';
        var aid = aweme.aweme_id != null ? String(aweme.aweme_id) : '';
        if(target && aid && aid!==target) return '';
        var v = aweme.video || (aweme.aweme && aweme.aweme.video);
        if(!v) return '';
        var u = urlFrom(v.download_addr, true);
        if(u) return u;
        try{
          var arr=(v.bitrate_info && v.bitrate_info.bitrate_array)||[];
          var best=null, bb=-1;
          for(var i=0;i<arr.length;i++){
            var b=arr[i];
            if(b && b.play_addr && (b.bitrate||0)>bb){ bb=b.bitrate||0; best=b.play_addr; }
          }
          if(best){ u=urlFrom(best, true); if(u) return u; }
        }catch(e){}
        return urlFrom(v.play_addr || v.playApi, true);
      }
      function findAweme(o, d){
        if(!o || typeof o!=='object' || d>20) return null;
        var aid = o.aweme_id != null ? String(o.aweme_id) : '';
        if(aid && o.video && (!target || aid===target)) return o;
        for(var k in o){
          try{ var r=findAweme(o[k], d+1); if(r) return r; }catch(e){}
        }
        return null;
      }
      function scanObj(o){
        if(window.__dyCleanUrl || !o) return;
        var a=findAweme(o,0);
        if(a){ var u=addrOf(a); if(u) window.__dyCleanUrl=u; }
      }
      function scan(text){
        if(window.__dyCleanUrl) return;
        if(!text || (text.indexOf('play_addr')<0 && text.indexOf('aweme_id')<0)) return;
        try{ scanObj(JSON.parse(text)); }catch(e){}
      }
      window.__dyScanNow=function(){
        try{ scanObj(window._ROUTER_DATA); }catch(e){}
        return window.__dyCleanUrl || '';
      };
      try{
        var oo=XMLHttpRequest.prototype.open, os=XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.open=function(m,u){ this.__u=u; return oo.apply(this,arguments); };
        XMLHttpRequest.prototype.send=function(){
          var self=this;
          this.addEventListener('load', function(){ try{scan(self.responseText);}catch(e){} });
          return os.apply(this,arguments);
        };
      }catch(e){}
      try{
        var of=window.fetch;
        if(of) window.fetch=function(){
          return of.apply(this,arguments).then(function(resp){
            try{ resp.clone().text().then(function(t){ scan(t); }).catch(function(){}); }catch(e){}
            return resp;
          });
        };
      }catch(e){}
      try{ window.__dyScanNow(); }catch(e){}
    })()
    """#

    static let jsHideOpenBtn = #"""
    (function(){
      if(window.__hideDone) return; window.__hideDone=true;
      var words=['打开抖音','立即打开','在抖音中','App内观看','去抖音','Open in Douyin'];
      function hide(){
        var all=document.querySelectorAll('button,a,div,span,p');
        for(var i=0;i<all.length;i++){
          var e=all[i], t=(e.innerText||e.textContent||'').trim();
          if(t.length>0 && t.length<18){
            for(var j=0;j<words.length;j++){
              if(t.indexOf(words[j])>=0){ e.style.setProperty('display','none','important'); break; }
            }
          }
        }
      }
      hide(); setInterval(hide, 900);
    })()
    """#

    /// 保存时现场扫描 SSR + 主视频指纹
    static let jsSaveSnapshot = #"""
    (function(){try{if(window.__dyScanNow)window.__dyScanNow();}catch(e){}
      var vs=document.querySelectorAll('video'),vh=window.innerHeight||800,b=null,bs=-1;
      for(var i=0;i<vs.length;i++){var v=vs[i],r=v.getBoundingClientRect();
        var s=v.currentSrc||v.src||'';if(s.indexOf('http')!==0)continue;
        if(r.bottom<0||r.top>vh)continue;
        var a=Math.max(0,r.width)*Math.max(0,r.height);
        var sc=a+Math.max(0,vh-Math.abs(r.top))*400;if(sc>bs){bs=sc;b=v;}}
      var d=b&&isFinite(b.duration)?Math.round(b.duration*1000):0;
      var w=b?(b.videoWidth||0):0,h=b?(b.videoHeight||0):0;
      var s=b?(b.currentSrc||b.src||''):'';
      return (window.__dyCleanUrl||'')+'|'+s+'|'+d+'|'+w+'|'+h;})()
    """#
}
