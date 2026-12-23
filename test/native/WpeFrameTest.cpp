// Fake only the platform boundary. The runner includes the actual patched frame
// callback, pixel converter and render-thread import below.
#include <array>
#include <atomic>
#include <cassert>
#include <functional>
#include <mutex>
#include <vector>
#include "simd_convert.h"

using namespace flutter_inappwebview_plugin;
using EGLDisplay = int;
using EGLint = int;
using gsize = size_t;
using guint = unsigned;
using WPEPixelFormat = int;
struct WPEBuffer {
  bool dma = true;
  unsigned planes = 1;
  uint64_t modifier = 0x123456789ULL;
  std::vector<uint8_t> bytes{1,2,3,255, 0,0,0,0, 4,5,6,255, 0,0,0,0};
};
using WPEBufferSHM = WPEBuffer;
using WPEBufferDMABuf = WPEBuffer;
using GBytes = WPEBuffer;
enum { EGL_NO_DISPLAY, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, EGL_WIDTH, EGL_HEIGHT,
       EGL_LINUX_DRM_FOURCC_EXT, EGL_NONE, GL_TEXTURE_2D, WPE_PIXEL_FORMAT_ARGB8888,
#define PLANE(i) EGL_DMA_BUF_PLANE##i##_FD_EXT, EGL_DMA_BUF_PLANE##i##_OFFSET_EXT, \
                 EGL_DMA_BUF_PLANE##i##_PITCH_EXT, EGL_DMA_BUF_PLANE##i##_MODIFIER_LO_EXT, \
                 EGL_DMA_BUF_PLANE##i##_MODIFIER_HI_EXT
       PLANE(0), PLANE(1), PLANE(2), PLANE(3) };
constexpr int GL_NO_ERROR = 0, EGL_NO_IMAGE_KHR = 0;
int display = 42, created = 0, destroyed = 0, binds = 0, error = 0, reads = 0;
bool fail_import = false, fail_bind = false, modifiers = true;
int eglGetCurrentDisplay() { return display; }
bool epoxy_has_gl_extension(const char*) { return true; }
bool epoxy_has_egl_extension(int, const char* ext) {
  return modifiers || !strstr(ext, "modifiers");
}
int eglCreateImageKHR(int d, int, int, void*, const int* attrs) {
  assert(d == 42 && attrs[1] == 1 && attrs[3] == 2);
  assert(attrs[6] == EGL_DMA_BUF_PLANE0_FD_EXT && attrs[7] == 10);
  if (modifiers) assert(attrs[13] == 0x23456789 && attrs[15] == 1);
  if (fail_import) return EGL_NO_IMAGE_KHR;
  return ++created;
}
void glEGLImageTargetTexture2DOES(int, int image) {
  assert(image == created);
  ++binds;
  error = fail_bind ? 1 : 0;
}
int glGetError() { int result = error; error = 0; return result; }
void eglDestroyImageKHR(int d, int image) { assert(d == display && image == ++destroyed); }

#define WPE_IS_BUFFER_DMA_BUF(b) ((b)->dma)
#define WPE_IS_BUFFER_SHM(b) (!(b)->dma)
#define WPE_BUFFER_DMA_BUF(b) (b)
#define WPE_BUFFER_SHM(b) (b)
#define WPE_IS_BUFFER(b) ((b) != nullptr)
int wpe_buffer_get_width(WPEBuffer*) { return 1; }
int wpe_buffer_get_height(WPEBuffer*) { return 2; }
unsigned wpe_buffer_dma_buf_get_n_planes(WPEBuffer* b) { return b->planes; }
uint64_t wpe_buffer_dma_buf_get_modifier(WPEBuffer* b) { return b->modifier; }
unsigned wpe_buffer_dma_buf_get_format(WPEBuffer*) { return 0; }
int wpe_buffer_dma_buf_get_fd(WPEBuffer*, unsigned i) { return 10 + i; }
unsigned wpe_buffer_dma_buf_get_offset(WPEBuffer*, unsigned) { return 0; }
unsigned wpe_buffer_dma_buf_get_stride(WPEBuffer*, unsigned) { return 8; }
GBytes* wpe_buffer_import_to_pixels(WPEBuffer* b, void*) { ++reads; return b; }
GBytes* wpe_buffer_shm_get_data(WPEBuffer* b) { return b; }
int wpe_buffer_shm_get_stride(WPEBuffer*) { return 8; }
int wpe_buffer_shm_get_format(WPEBuffer*) { return WPE_PIXEL_FORMAT_ARGB8888; }
void wpe_view_buffer_released(void*, WPEBuffer*) {}
const void* g_bytes_get_data(GBytes* b, gsize* size) { *size = b->bytes.size(); return b->bytes.data(); }
void debugLog(const char*) {}
void g_message(const char*) {}
void g_warning(const char*) {}

#include "modu_wpe_frame.h"

struct InAppWebView {
  struct Frame { unsigned width, height; std::vector<uint8_t> data; };
  static constexpr int kNumBuffers = 3;
  std::array<Frame,kNumBuffers> pixel_buffers_;
  std::mutex wpe_buffer_mutex_, buffer_swap_mutex_;
  std::atomic<bool> is_disposing_{false}, skip_pixel_readback_{true};
  std::atomic<size_t> write_buffer_index_{0}, read_buffer_index_{1};
  WPEBuffer* current_buffer_ = nullptr;
  void* wpe_view_ = nullptr;
  uint32_t current_buffer_width_ = 0, current_buffer_height_ = 0;
  std::function<void()> on_frame_available_;
  void OnWpePlatformBufferRendered(WPEBuffer*);
  bool StoreFramePixels(WPEBuffer*, uint32_t, uint32_t);
  bool BindCurrentDmaBuf(uint32_t*, uint32_t*);
  auto& pixels() { return pixel_buffers_[read_buffer_index_].data; }
};
#include "frame_methods.inc"

int main() {
  uint32_t w = 0, h = 0;
  WPEBuffer a, b;
  InAppWebView gl;
  a.planes = 4;
  gl.OnWpePlatformBufferRendered(&a);
  assert(gl.BindCurrentDmaBuf(&w, &h) && w == 1 && h == 2);
  assert(created == 1 && binds == 1 && destroyed == 1 && reads == 0);
  const std::vector<uint8_t> expected{3,2,1,255,6,5,4,255};

  for (int failure = 0; failure < 4; ++failure) {
    InAppWebView view;
    display = failure == 0 ? 0 : 42;
    fail_import = failure == 1;
    fail_bind = failure == 2;
    modifiers = failure != 3;
    view.OnWpePlatformBufferRendered(&a);
    assert(!view.BindCurrentDmaBuf(&w, &h));
    assert(view.pixels() == expected && created == destroyed);
    assert(!view.skip_pixel_readback_);
    view.OnWpePlatformBufferRendered(&b);
    assert(view.pixels() == expected);
  }
  assert(created == 2 && reads == 8);
  modifiers = true;
  gl.OnWpePlatformBufferRendered(&b);
  assert(gl.BindCurrentDmaBuf(&w, &h) && created == 3 && destroyed == 3);

  InAppWebView pixel;
  pixel.skip_pixel_readback_ = false;
  pixel.OnWpePlatformBufferRendered(&a);
  assert(pixel.pixels() == expected && reads == 9);
  b.bytes.resize(3);
  assert(!pixel.StoreFramePixels(&b, 1, 2));
  a.dma = false;
  gl.OnWpePlatformBufferRendered(&a);
  assert(!gl.BindCurrentDmaBuf(&w, &h) && gl.skip_pixel_readback_);
  assert(gl.pixels().size() >= expected.size());
  assert(std::equal(expected.begin(), expected.end(), gl.pixels().begin()));
}
