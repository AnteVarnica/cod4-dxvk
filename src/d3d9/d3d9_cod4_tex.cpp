#include "d3d9_cod4_tex.h"

#include <algorithm>
#include <cctype>
#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <windows.h>

namespace fs = std::filesystem;

namespace dxvk {

  namespace {

    constexpr uint32_t DDS_MAGIC   = 0x20534444u;
    constexpr uint32_t FOURCC_DXT1 = 0x31545844u;
    constexpr uint32_t FOURCC_DXT3 = 0x33545844u;
    constexpr uint32_t FOURCC_DXT5 = 0x35545844u;
    constexpr uint32_t FOURCC_ATI2 = 0x32495441u;
    constexpr uint32_t FOURCC_DX10 = 0x30315844u;

    struct DdsPixelFormat {
      uint32_t size;
      uint32_t flags;
      uint32_t fourCC;
      uint32_t rgbBitCount;
      uint32_t rBitMask;
      uint32_t gBitMask;
      uint32_t bBitMask;
      uint32_t aBitMask;
    };

    struct DdsHeader {
      uint32_t       size;
      uint32_t       flags;
      uint32_t       height;
      uint32_t       width;
      uint32_t       pitchOrLinearSize;
      uint32_t       depth;
      uint32_t       mipMapCount;
      uint32_t       reserved1[11];
      DdsPixelFormat ddspf;
      uint32_t       caps;
      uint32_t       caps2;
      uint32_t       caps3;
      uint32_t       caps4;
      uint32_t       reserved2;
    };

    struct DdsHeaderDx10 {
      uint32_t dxgiFormat;
      uint32_t resourceDimension;
      uint32_t miscFlag;
      uint32_t arraySize;
      uint32_t miscFlags2;
    };

    VkFormat dxgiToVkFormat(uint32_t dxgi) {
      switch (dxgi) {
        case 28: return VK_FORMAT_R8G8B8A8_UNORM;
        case 29: return VK_FORMAT_R8G8B8A8_SRGB;
        case 87: return VK_FORMAT_B8G8R8A8_UNORM;
        case 91: return VK_FORMAT_B8G8R8A8_SRGB;
        case 71: return VK_FORMAT_BC1_RGBA_UNORM_BLOCK;
        case 72: return VK_FORMAT_BC1_RGBA_SRGB_BLOCK;
        case 74: return VK_FORMAT_BC2_UNORM_BLOCK;
        case 75: return VK_FORMAT_BC2_SRGB_BLOCK;
        case 77: return VK_FORMAT_BC3_UNORM_BLOCK;
        case 78: return VK_FORMAT_BC3_SRGB_BLOCK;
        case 80: return VK_FORMAT_BC4_UNORM_BLOCK;
        case 83: return VK_FORMAT_BC5_UNORM_BLOCK;
        case 98: return VK_FORMAT_BC7_UNORM_BLOCK;
        case 99: return VK_FORMAT_BC7_SRGB_BLOCK;
        default: return VK_FORMAT_UNDEFINED;
      }
    }

    uint32_t vkToDxgiFormat(VkFormat fmt) {
      switch (fmt) {
        case VK_FORMAT_R8G8B8A8_UNORM:       return 28;
        case VK_FORMAT_R8G8B8A8_SRGB:        return 29;
        case VK_FORMAT_B8G8R8A8_UNORM:       return 87;
        case VK_FORMAT_B8G8R8A8_SRGB:        return 91;
        case VK_FORMAT_BC1_RGB_UNORM_BLOCK:
        case VK_FORMAT_BC1_RGBA_UNORM_BLOCK: return 71;
        case VK_FORMAT_BC1_RGB_SRGB_BLOCK:
        case VK_FORMAT_BC1_RGBA_SRGB_BLOCK:  return 72;
        case VK_FORMAT_BC2_UNORM_BLOCK:      return 74;
        case VK_FORMAT_BC2_SRGB_BLOCK:       return 75;
        case VK_FORMAT_BC3_UNORM_BLOCK:      return 77;
        case VK_FORMAT_BC3_SRGB_BLOCK:       return 78;
        case VK_FORMAT_BC4_UNORM_BLOCK:      return 80;
        case VK_FORMAT_BC5_UNORM_BLOCK:      return 83;
        case VK_FORMAT_BC7_UNORM_BLOCK:      return 98;
        case VK_FORMAT_BC7_SRGB_BLOCK:       return 99;
        default:                             return 0;
      }
    }

    uint64_t fnv1aUpdate(uint64_t h, const uint8_t* ptr, size_t len) {
      for (size_t i = 0; i < len; ++i) {
        h ^= ptr[i];
        h *= 1099511628211ull;
      }
      return h;
    }

  }

  Cod4TextureManager& Cod4TextureManager::instance() {
    static Cod4TextureManager s_instance;
    return s_instance;
  }

  Cod4TextureManager::Cod4TextureManager() {
    std::error_code ec;
    char exePath[MAX_PATH] = {};
    DWORD exeLen = GetModuleFileNameA(nullptr, exePath, MAX_PATH);
    fs::path baseDir = (exeLen > 0 && exeLen < MAX_PATH)
      ? fs::path(exePath).parent_path()
      : fs::current_path(ec);

    char dumpBuf[16] = {};
    DWORD dumpEnvLen = GetEnvironmentVariableA("COD4_TEX_DUMP", dumpBuf, sizeof(dumpBuf));
    char ovrBuf[16] = {};
    DWORD ovrEnvLen = GetEnvironmentVariableA("COD4_TEX_OVERRIDE", ovrBuf, sizeof(ovrBuf));

    bool dumpFlagFile = fs::exists(baseDir / "cod4_dump.enable", ec);
    m_dumpEnabled     = dumpFlagFile || (dumpEnvLen > 0 && dumpBuf[0] == '1');
    m_overrideEnabled = (ovrEnvLen == 0) || (ovrBuf[0] != '0');

    m_dumpDir     = (baseDir / "cod4_dump").string();
    m_overrideDir = (baseDir / "cod4_override").string();

    if (m_dumpEnabled) {
      std::error_code ec;
      fs::create_directories(m_dumpDir, ec);
    }

    if (m_overrideEnabled) {
      std::error_code ec;
      if (fs::exists(m_overrideDir, ec) && fs::is_directory(m_overrideDir, ec)) {
        for (const auto& entry : fs::directory_iterator(m_overrideDir, ec)) {
          if (!entry.is_regular_file())
            continue;
          auto ext = entry.path().extension().string();
          std::transform(ext.begin(), ext.end(), ext.begin(),
            [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
          if (ext != ".dds")
            continue;
          auto stem = entry.path().stem().string();
          try {
            size_t pos = 0;
            uint64_t hash = std::stoull(stem, &pos, 16);
            if (pos == stem.size())
              m_overrides.emplace(hash, entry.path().string());
          } catch (...) {
          }
        }
      }
    }

    std::ofstream log((baseDir / "cod4_dxvk.log").string(), std::ios::trunc);
    if (log) {
      log << "Cod4TextureManager init\n"
          << "baseDir=" << baseDir.string() << "\n"
          << "dumpEnabled=" << (m_dumpEnabled ? 1 : 0) << "\n"
          << "overrideEnabled=" << (m_overrideEnabled ? 1 : 0) << "\n"
          << "overrideCount=" << m_overrides.size() << "\n";
    }
  }

  void Cod4TextureManager::getFormatMetrics(
    VkFormat  format,
    uint32_t& blockSize,
    uint32_t& blockBytes,
    bool&     compressed) {
    switch (format) {
      case VK_FORMAT_BC1_RGB_UNORM_BLOCK:
      case VK_FORMAT_BC1_RGB_SRGB_BLOCK:
      case VK_FORMAT_BC1_RGBA_UNORM_BLOCK:
      case VK_FORMAT_BC1_RGBA_SRGB_BLOCK:
      case VK_FORMAT_BC4_UNORM_BLOCK:
        blockSize  = 4;
        blockBytes = 8;
        compressed = true;
        return;

      case VK_FORMAT_BC2_UNORM_BLOCK:
      case VK_FORMAT_BC2_SRGB_BLOCK:
      case VK_FORMAT_BC3_UNORM_BLOCK:
      case VK_FORMAT_BC3_SRGB_BLOCK:
      case VK_FORMAT_BC5_UNORM_BLOCK:
      case VK_FORMAT_BC7_UNORM_BLOCK:
      case VK_FORMAT_BC7_SRGB_BLOCK:
        blockSize  = 4;
        blockBytes = 16;
        compressed = true;
        return;

      case VK_FORMAT_R8G8B8A8_UNORM:
      case VK_FORMAT_R8G8B8A8_SRGB:
      case VK_FORMAT_B8G8R8A8_UNORM:
      case VK_FORMAT_B8G8R8A8_SRGB:
        blockSize  = 1;
        blockBytes = 4;
        compressed = false;
        return;

      default:
        blockSize  = 0;
        blockBytes = 0;
        compressed = false;
        return;
    }
  }

  uint64_t Cod4TextureManager::computeHash(
    const void* data,
    uint32_t    width,
    uint32_t    height,
    uint32_t    rowPitch,
    VkFormat    format) const {
    uint32_t blockSize = 0, blockBytes = 0;
    bool compressed = false;
    getFormatMetrics(format, blockSize, blockBytes, compressed);
    if (!data || blockSize == 0 || width < 32 || height < 32)
      return 0;

    uint32_t rows     = std::max(1u, (height + blockSize - 1) / blockSize);
    uint32_t tightRow = std::max(1u, (width + blockSize - 1) / blockSize) * blockBytes;
    uint32_t stride   = rowPitch >= tightRow ? rowPitch : tightRow;

    uint64_t h = 14695981039346656037ull;
    uint32_t meta[3] = { width, height, static_cast<uint32_t>(format) };
    h = fnv1aUpdate(h, reinterpret_cast<const uint8_t*>(meta), sizeof(meta));

    const auto* src = static_cast<const uint8_t*>(data);
    for (uint32_t r = 0; r < rows; ++r)
      h = fnv1aUpdate(h, src + size_t(r) * stride, tightRow);

    return h;
  }

  void Cod4TextureManager::dumpTexture(
    uint64_t    hash,
    const void* data,
    uint32_t    width,
    uint32_t    height,
    uint32_t    rowPitch,
    VkFormat    format) {
    if (!m_dumpEnabled || hash == 0 || !data)
      return;

    uint32_t blockSize = 0, blockBytes = 0;
    bool compressed = false;
    getFormatMetrics(format, blockSize, blockBytes, compressed);
    if (blockSize == 0)
      return;

    {
      std::lock_guard<std::mutex> lock(m_dumpMutex);
      if (!m_dumped.insert(hash).second)
        return;
    }

    char name[32];
    std::snprintf(name, sizeof(name), "%016" PRIx64 ".dds", hash);
    std::string outPath = m_dumpDir + "/" + name;

    uint32_t rows     = std::max(1u, (height + blockSize - 1) / blockSize);
    uint32_t tightRow = std::max(1u, (width + blockSize - 1) / blockSize) * blockBytes;
    uint32_t stride   = rowPitch >= tightRow ? rowPitch : tightRow;

    DdsHeader hdr = {};
    hdr.size              = sizeof(DdsHeader);
    hdr.flags             = 0x1u | 0x2u | 0x4u | 0x1000u | (compressed ? 0x80000u : 0x8u);
    hdr.height            = height;
    hdr.width             = width;
    hdr.pitchOrLinearSize = compressed ? (tightRow * rows) : tightRow;
    hdr.mipMapCount       = 1;
    hdr.ddspf.size        = sizeof(DdsPixelFormat);
    hdr.caps              = 0x1000u;

    bool writeDx10 = false;
    DdsHeaderDx10 dx10 = {};

    if (format == VK_FORMAT_BC1_RGB_UNORM_BLOCK || format == VK_FORMAT_BC1_RGBA_UNORM_BLOCK ||
        format == VK_FORMAT_BC1_RGB_SRGB_BLOCK  || format == VK_FORMAT_BC1_RGBA_SRGB_BLOCK) {
      hdr.ddspf.flags  = 0x4u;
      hdr.ddspf.fourCC = FOURCC_DXT1;
    } else if (format == VK_FORMAT_BC2_UNORM_BLOCK || format == VK_FORMAT_BC2_SRGB_BLOCK) {
      hdr.ddspf.flags  = 0x4u;
      hdr.ddspf.fourCC = FOURCC_DXT3;
    } else if (format == VK_FORMAT_BC3_UNORM_BLOCK || format == VK_FORMAT_BC3_SRGB_BLOCK) {
      hdr.ddspf.flags  = 0x4u;
      hdr.ddspf.fourCC = FOURCC_DXT5;
    } else {
      uint32_t dxgi = vkToDxgiFormat(format);
      if (dxgi == 0)
        return;
      hdr.ddspf.flags        = 0x4u;
      hdr.ddspf.fourCC       = FOURCC_DX10;
      dx10.dxgiFormat        = dxgi;
      dx10.resourceDimension = 3;
      dx10.arraySize         = 1;
      writeDx10              = true;
    }

    std::ofstream out(outPath, std::ios::binary | std::ios::trunc);
    if (!out)
      return;

    out.write(reinterpret_cast<const char*>(&DDS_MAGIC), sizeof(DDS_MAGIC));
    out.write(reinterpret_cast<const char*>(&hdr), sizeof(hdr));
    if (writeDx10)
      out.write(reinterpret_cast<const char*>(&dx10), sizeof(dx10));

    const auto* src = static_cast<const uint8_t*>(data);
    for (uint32_t r = 0; r < rows; ++r)
      out.write(reinterpret_cast<const char*>(src + size_t(r) * stride), tightRow);
  }

  bool Cod4TextureManager::hasOverride(uint64_t hash) const {
    return m_overrideEnabled && hash != 0 && m_overrides.find(hash) != m_overrides.end();
  }

  bool Cod4TextureManager::loadOverride(uint64_t hash, Cod4TextureData& out) const {
    if (!m_overrideEnabled || hash == 0)
      return false;
    auto it = m_overrides.find(hash);
    if (it == m_overrides.end())
      return false;
    return parseDds(it->second, out);
  }

  bool Cod4TextureManager::parseDds(const std::string& path, Cod4TextureData& out) {
    std::ifstream in(path, std::ios::binary | std::ios::ate);
    if (!in)
      return false;

    std::streamsize fileSize = in.tellg();
    if (fileSize < static_cast<std::streamsize>(sizeof(uint32_t) + sizeof(DdsHeader)))
      return false;
    in.seekg(0, std::ios::beg);

    uint32_t magic = 0;
    DdsHeader hdr = {};
    in.read(reinterpret_cast<char*>(&magic), sizeof(magic));
    in.read(reinterpret_cast<char*>(&hdr), sizeof(hdr));
    if (magic != DDS_MAGIC || hdr.size != sizeof(DdsHeader))
      return false;

    VkFormat fmt = VK_FORMAT_UNDEFINED;
    if (hdr.ddspf.flags & 0x4u) {
      if (hdr.ddspf.fourCC == FOURCC_DX10) {
        DdsHeaderDx10 dx10 = {};
        if (!in.read(reinterpret_cast<char*>(&dx10), sizeof(dx10)))
          return false;
        fmt = dxgiToVkFormat(dx10.dxgiFormat);
      } else if (hdr.ddspf.fourCC == FOURCC_DXT1) {
        fmt = VK_FORMAT_BC1_RGBA_UNORM_BLOCK;
      } else if (hdr.ddspf.fourCC == FOURCC_DXT3) {
        fmt = VK_FORMAT_BC2_UNORM_BLOCK;
      } else if (hdr.ddspf.fourCC == FOURCC_DXT5) {
        fmt = VK_FORMAT_BC3_UNORM_BLOCK;
      } else if (hdr.ddspf.fourCC == FOURCC_ATI2) {
        fmt = VK_FORMAT_BC5_UNORM_BLOCK;
      }
    } else if (hdr.ddspf.rgbBitCount == 32) {
      fmt = (hdr.ddspf.rBitMask == 0x000000FFu)
        ? VK_FORMAT_R8G8B8A8_UNORM
        : VK_FORMAT_B8G8R8A8_UNORM;
    }

    uint32_t blockSize = 0, blockBytes = 0;
    bool compressed = false;
    getFormatMetrics(fmt, blockSize, blockBytes, compressed);
    if (blockSize == 0 || hdr.width == 0 || hdr.height == 0)
      return false;

    uint32_t mipCount     = std::max(1u, hdr.mipMapCount);
    size_t payloadOffset  = static_cast<size_t>(in.tellg());
    size_t payloadBytes   = static_cast<size_t>(fileSize) - payloadOffset;

    out.width        = hdr.width;
    out.height       = hdr.height;
    out.mipLevels    = 0;
    out.format       = fmt;
    out.isCompressed = compressed;
    out.mips.clear();

    size_t cursor = 0;
    uint32_t w = hdr.width;
    uint32_t h = hdr.height;
    for (uint32_t m = 0; m < mipCount; ++m) {
      uint32_t bw      = std::max(1u, (w + blockSize - 1) / blockSize);
      uint32_t bh      = std::max(1u, (h + blockSize - 1) / blockSize);
      uint32_t pitch   = bw * blockBytes;
      size_t mipBytes  = size_t(pitch) * bh;
      if (cursor + mipBytes > payloadBytes)
        break;
      out.mips.push_back({ w, h, cursor, mipBytes, pitch });
      cursor += mipBytes;
      w = std::max(1u, w >> 1);
      h = std::max(1u, h >> 1);
    }

    if (out.mips.empty())
      return false;

    out.mipLevels = static_cast<uint32_t>(out.mips.size());
    out.bytes.resize(cursor);
    if (!in.read(reinterpret_cast<char*>(out.bytes.data()), static_cast<std::streamsize>(cursor)))
      return false;

    return true;
  }

}
