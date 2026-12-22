// Standalone libav worker. URL including the secret is received on stdin only.
// Protocol: one destination line, then [u64 frame index, u32 stereo samples,
#include <libavcodec/avcodec.h>
// tightly packed BGRA, interleaved Float32 samples at 48 kHz] in native endian.
#include <libavformat/avformat.h>
#include <libavutil/audio_fifo.h>
#include <libavutil/opt.h>
#include <libavutil/error.h>
#include <libswscale/swscale.h>
#include <libswresample/swresample.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>

static AVFormatContext *out;
static AVPacket *packet;
static int64_t bytes, videoPackets;
static void check(int status, int line) {
    if (status >= 0) return;
    char why[AV_ERROR_MAX_STRING_SIZE];
    av_strerror(status,why,sizeof(why));
    fprintf(stderr,"Encodeur %d · %s\n",line,why);
    exit(2);
}
#define OK(x) check((x),__LINE__)
static void encode(AVCodecContext *ctx, AVStream *stream, AVFrame *frame) {
    OK(avcodec_send_frame(ctx,frame));
    for (;;) {
        int result = avcodec_receive_packet(ctx,packet);
        if (result == AVERROR(EAGAIN) || result == AVERROR_EOF) return;
        OK(result);
        av_packet_rescale_ts(packet,ctx->time_base,stream->time_base);
        packet->stream_index = stream->index;
        int n = packet->size;
        OK(av_interleaved_write_frame(out,packet));
        if (out->pb && out->pb->error) OK(out->pb->error);
        bytes += n;
        if (ctx->codec_type == AVMEDIA_TYPE_VIDEO) videoPackets++;
    }
}
static AVStream *add(AVCodecContext *ctx, AVDictionary **options) {
    if (out->oformat->flags & AVFMT_GLOBALHEADER) ctx->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    OK(avcodec_open2(ctx,ctx->codec,options));
    AVStream *stream = avformat_new_stream(out,NULL);
    if (!stream) exit(3);
    stream->time_base = ctx->time_base;
    OK(avcodec_parameters_from_context(stream->codecpar,ctx));
    return stream;
}
static void report(void) {
    printf("%lld %lld\n",(long long)videoPackets,(long long)bytes);
    fflush(stdout);
}
int main(int argc, char **argv) {
    if (argc != 14) return 1;
    signal(SIGPIPE,SIG_IGN);
    av_log_set_level(!strcmp(argv[13],"check") ? AV_LOG_ERROR : AV_LOG_QUIET);
    int h=atoi(argv[1]),w=h*16/9,fps=atoi(argv[2]),kbps=atoi(argv[3]),gop=atoi(argv[4]);
    int rate=atoi(argv[5]),channels=atoi(argv[6]),audioRate=atoi(argv[7]),cbr=atoi(argv[8]);
    int hardware=!strcmp(argv[9],"h264_videotoolbox"), network=!strcmp(argv[12],"flv");
    if (h<180 || h>2160 || fps<1 || fps>60 || channels<1 || channels>2 || kbps<100 || kbps>150000) return 2;
    char url[8192];
    if (!fgets(url,sizeof(url),stdin)) return 3;
    url[strcspn(url,"\r\n")]=0;
    if (network ? (strncmp(url,"rtmps://",8) && strncmp(url,"rtmp://",7)) : (url[0]!='/' || access(url,F_OK)==0)) return 4;
    avformat_network_init();
    OK(avformat_alloc_output_context2(&out,NULL,argv[12],url));
    const AVCodec *vc=avcodec_find_encoder_by_name(argv[9]), *ac=avcodec_find_encoder(AV_CODEC_ID_AAC);
    if (!vc || !ac) return 5;
    AVCodecContext *v=avcodec_alloc_context3(vc), *a=avcodec_alloc_context3(ac);
    if (!v || !a) return 6;
    v->width=w; v->height=h;
    v->framerate=(AVRational){fps,1}; v->time_base=(AVRational){1,fps};
    v->pix_fmt=AV_PIX_FMT_YUV420P;
    v->colorspace=AVCOL_SPC_BT709; v->color_trc=AVCOL_TRC_BT709; v->color_primaries=AVCOL_PRI_BT709;
    v->bit_rate=kbps*1000; v->gop_size=gop*fps; v->max_b_frames=0;
    if (cbr) {
        v->rc_max_rate=v->rc_min_rate=v->bit_rate;
        v->rc_buffer_size=v->bit_rate*2;
    }
    AVDictionary *opts=NULL;
    v->profile=!strcmp(argv[10],"main") ? AV_PROFILE_H264_MAIN : AV_PROFILE_H264_HIGH;
    if (hardware) {
        av_dict_set(&opts,"realtime","1",0);
        av_dict_set(&opts,"allow_sw","0",0);
        if (cbr) av_dict_set(&opts,"constant_bit_rate","1",0);
    } else {
        av_dict_set(&opts,"preset",argv[11],0);
        av_dict_set(&opts,"tune","zerolatency",0);
        if (cbr) av_dict_set(&opts,"x264-params","nal-hrd=cbr:force-cfr=1",0);
    }
    AVStream *vs=add(v,&opts);
    av_dict_free(&opts);
    vs->avg_frame_rate=v->framerate;
    a->sample_rate=rate; a->time_base=(AVRational){1,rate}; a->bit_rate=audioRate*1000;
    a->sample_fmt=AV_SAMPLE_FMT_FLTP;
    av_channel_layout_default(&a->ch_layout,channels);
    AVStream *as=add(a,NULL);
    if (!strcmp(argv[13],"check")) return 0;
    av_dict_set(&opts,"rw_timeout","8000000",0);
    if (!strncmp(url,"rtmps://",8)) av_dict_set(&opts,"tls_verify","1",0);
    OK(avio_open2(&out->pb,url,AVIO_FLAG_WRITE,NULL,&opts));
    av_dict_free(&opts);
    if (!strcmp(argv[12],"mp4") || !strcmp(argv[12],"mov")) av_dict_set(&opts,"movflags","frag_keyframe+empty_moov+default_base_moof",0);
    if (network) av_dict_set(&opts,"flvflags","no_duration_filesize",0);
    OK(avformat_write_header(out,&opts));
    av_dict_free(&opts);
    report();
    packet=av_packet_alloc();
    AVFrame *vf=av_frame_alloc(),*af=av_frame_alloc();
    vf->width=w; vf->height=h; vf->format=v->pix_fmt;
    af->format=a->sample_fmt; af->sample_rate=rate; af->nb_samples=a->frame_size;
    OK(av_channel_layout_copy(&af->ch_layout,&a->ch_layout));
    OK(av_frame_get_buffer(vf,32)); OK(av_frame_get_buffer(af,32));
    struct SwsContext *scale=sws_getContext(w,h,AV_PIX_FMT_BGRA,w,h,v->pix_fmt,SWS_FAST_BILINEAR,NULL,NULL,NULL);
    if (!scale) return 7;
    const int *matrix=sws_getCoefficients(SWS_CS_ITU709);
    sws_setColorspaceDetails(scale,matrix,1,matrix,0,0,1<<16,1<<16);
    SwrContext *swr=NULL;
    AVChannelLayout stereo=AV_CHANNEL_LAYOUT_STEREO;
    OK(swr_alloc_set_opts2(&swr,&a->ch_layout,a->sample_fmt,rate,&stereo,AV_SAMPLE_FMT_FLT,48000,0,NULL));
    OK(swr_init(swr));
    AVAudioFifo *fifo=av_audio_fifo_alloc(a->sample_fmt,channels,8192);
    uint8_t **converted=NULL;
    OK(av_samples_alloc_array_and_samples(&converted,NULL,channels,49000,a->sample_fmt,0));
    uint8_t *video=av_malloc((size_t)w*h*4),*audio=av_malloc(48000*8);
    if (!audio || !video || !fifo) return 8;
    uint64_t index;
    uint32_t samples;
    int64_t pts=0;
    while (fread(&index,8,1,stdin)==1) {
        if (fread(&samples,4,1,stdin)!=1 || samples>48000) return 9;
        if (fread(video,(size_t)w*h*4,1,stdin)!=1 || fread(audio,samples*8,1,stdin)!=1) return 10;
        OK(av_frame_make_writable(vf));
        const uint8_t *planes[]={video,NULL,NULL,NULL}; int strides[]={w*4,0,0,0};
        OK(sws_scale(scale,planes,strides,0,h,vf->data,vf->linesize));
        vf->pts=index;
        encode(v,vs,vf);
        const uint8_t *source[]={audio};
        int count=swr_convert(swr,converted,49000,source,samples);
        OK(count);
        OK(av_audio_fifo_write(fifo,(void **)converted,count));
        while (av_audio_fifo_size(fifo)>=af->nb_samples) {
            OK(av_frame_make_writable(af));
            OK(av_audio_fifo_read(fifo,(void **)af->data,af->nb_samples));
            af->pts=pts; pts+=af->nb_samples;
            encode(a,as,af);
        }
        if (index%(fps/2+1)==0) report();
    }
    int tail=av_audio_fifo_size(fifo);
    if (tail) {
        OK(av_frame_make_writable(af));
        OK(av_audio_fifo_read(fifo,(void **)af->data,tail));
        af->pts=pts; af->nb_samples=tail;
        encode(a,as,af);
    }
    encode(v,vs,NULL); encode(a,as,NULL);
    OK(av_write_trailer(out)); OK(avio_closep(&out->pb));
    report();
    return 0;
}
