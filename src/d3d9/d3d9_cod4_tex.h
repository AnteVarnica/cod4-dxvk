#pragma once

#include <cstdint>
#include <string>
#include <vector>
#include <unordered_map>
#include <unordered_set>
#include <mutex>
#include <vulkan/vulkan_core.h>

namespace dxvk {

  struct Cod4MipSlice {
    uint32_t width;
    uint32_t height;
    size_t   offset;
    size_t   size;
    uint32_t rowPitch;
  };

  struct Cod4TextureData {
    uint32_t                  width;
    uint32_t                  height;
    uint32_t                  mipLevels;
    VkFormat                  format;
    bool                      isCompressed;
    std::vector<Cod4MipSlice> mips;
    std::vector<uint8_t>      bytes;
  };

  class Cod4TextureManager {
  public:
    static Cod4TextureManager& instance();

    bool isDumpEnabled() const { return m_dumpEnabled; }
    bool isOverrideEnabled() const { return m_overrideEnabled; }

    uint64_t computeHash(
      const void* data,
      uint32_t    width,
      uint32_t    height,
      uint32_t    rowPitch,
      VkFormat    format) const;

    void dumpTexture(
      uint64_t    hash,
      const void* data,
      uint32_t    width,
      uint32_t    height,
      uint32_t    rowPitch,
      VkFormat    format);

    bool hasOverride(uint64_t hash) const;
    bool loadOverride(uint64_t hash, Cod4TextureData& out) const;

  private:
    Cod4TextureManager();

    bool        m_dumpEnabled = false;
    bool        m_overrideEnabled = false;
    std::string m_dumpDir;
    std::string m_overrideDir;

    std::unordered_map<uint64_t, std::string> m_overrides;
    std::unordered_set<uint64_t>              m_dumped;
    std::mutex                                m_dumpMutex;

    static void getFormatMetrics(
      VkFormat  format,
      uint32_t& blockSize,
      uint32_t& blockBytes,
      bool&     compressed);

    static bool parseDds(
      const std::string& path,
      Cod4TextureData&   out);
  };

}
