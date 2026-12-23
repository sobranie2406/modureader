#pragma once

// Called on Flutter's GL thread, with the frame locked and texture already bound.
// Only DMA-BUF descriptors cross displays. An EGLImage belongs to its EGLDisplay.
namespace modu {
inline bool BindDmaBuf(WPEBufferDMABuf* buffer, int width, int height) {
  EGLDisplay display = eglGetCurrentDisplay();
  if (display == EGL_NO_DISPLAY || width <= 0 || height <= 0 ||
      !epoxy_has_egl_extension(display, "EGL_EXT_image_dma_buf_import") ||
      !epoxy_has_gl_extension("GL_OES_EGL_image"))
    return false;

  const auto count = wpe_buffer_dma_buf_get_n_planes(buffer);
  const auto modifier = wpe_buffer_dma_buf_get_modifier(buffer);
  constexpr uint64_t invalid = (uint64_t{1} << 56) - 1;  // DRM_FORMAT_MOD_INVALID
  const bool modifiers = epoxy_has_egl_extension(display, "EGL_EXT_image_dma_buf_import_modifiers");
  if (!count || count > 4 || (!modifiers && (count > 3 || (modifier && modifier != invalid))))
    return false;

  static constexpr EGLint planes[][5] = {
#define MODU_PLANE(i) {EGL_DMA_BUF_PLANE##i##_FD_EXT, EGL_DMA_BUF_PLANE##i##_OFFSET_EXT, \
                       EGL_DMA_BUF_PLANE##i##_PITCH_EXT, EGL_DMA_BUF_PLANE##i##_MODIFIER_LO_EXT, \
                       EGL_DMA_BUF_PLANE##i##_MODIFIER_HI_EXT}
      MODU_PLANE(0), MODU_PLANE(1), MODU_PLANE(2), MODU_PLANE(3)
#undef MODU_PLANE
  };
  EGLint attrs[6 + 4 * 10 + 1] = {
      EGL_WIDTH, width, EGL_HEIGHT, height, EGL_LINUX_DRM_FOURCC_EXT,
      static_cast<EGLint>(wpe_buffer_dma_buf_get_format(buffer))};
  auto next = attrs + 6;
  for (unsigned i = 0; i < count; ++i) {
    const auto fd = wpe_buffer_dma_buf_get_fd(buffer, i);
    const auto stride = wpe_buffer_dma_buf_get_stride(buffer, i);
    const auto offset = wpe_buffer_dma_buf_get_offset(buffer, i);
    if (fd < 0 || !stride || stride > INT32_MAX || offset > INT32_MAX) return false;
    const EGLint values[] = {fd, static_cast<EGLint>(offset), static_cast<EGLint>(stride),
                             static_cast<EGLint>(modifier), static_cast<EGLint>(modifier >> 32)};
    for (int j = 0; j < (modifiers && modifier != invalid ? 5 : 3); ++j) {
      *next++ = planes[i][j];
      *next++ = values[j];
    }
  }
  *next = EGL_NONE;
  const auto image = eglCreateImageKHR(display, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT,
                                       nullptr, attrs);
  if (image == EGL_NO_IMAGE_KHR) return false;
  // A successful import alone does not guarantee GL can sample this format.
  glGetError();  // Discard any earlier error from the shared Flutter context.
  glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, image);
  const bool bound = glGetError() == GL_NO_ERROR;
  eglDestroyImageKHR(display, image);
  return bound;
}
}  // namespace modu
