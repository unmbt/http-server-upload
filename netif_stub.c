#include <moonbit.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <stdlib.h>
#pragma comment(lib, "ws2_32.lib")
#pragma comment(lib, "iphlpapi.lib")
#else
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <sys/socket.h>
#endif

static moonbit_bytes_t hsu_copy_cstr(const char *s) {
  int32_t len = (int32_t)strlen(s);
  moonbit_bytes_t out = moonbit_make_bytes(len, 0);
  if (len > 0) {
    memcpy(out, s, (size_t)len);
  }
  return out;
}

moonbit_bytes_t hsu_list_network_urls_utf8(int32_t port) {
  char out_buf[4096];
  size_t offset = 0;
  out_buf[0] = '\0';

#ifdef _WIN32
  WSADATA wsa_data;
  int wsa_ok = (WSAStartup(MAKEWORD(2, 2), &wsa_data) == 0);
  ULONG buf_len = 16384;
  PIP_ADAPTER_ADDRESSES addresses = (PIP_ADAPTER_ADDRESSES)malloc(buf_len);
  if (addresses != NULL) {
    ULONG flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER;
    ULONG ret = GetAdaptersAddresses(AF_UNSPEC, flags, NULL, addresses, &buf_len);
    if (ret == ERROR_BUFFER_OVERFLOW) {
      free(addresses);
      addresses = (PIP_ADAPTER_ADDRESSES)malloc(buf_len);
      if (addresses != NULL) {
        ret = GetAdaptersAddresses(AF_UNSPEC, flags, NULL, addresses, &buf_len);
      }
    }
    if (ret == NO_ERROR && addresses != NULL) {
      for (PIP_ADAPTER_ADDRESSES cur = addresses; cur != NULL; cur = cur->Next) {
        if (cur->OperStatus != IfOperStatusUp) {
          continue;
        }
        for (PIP_ADAPTER_UNICAST_ADDRESS ua = cur->FirstUnicastAddress; ua != NULL; ua = ua->Next) {
          if (ua->Address.lpSockaddr == NULL) {
            continue;
          }
          int family = ua->Address.lpSockaddr->sa_family;
          char ip_str[INET6_ADDRSTRLEN];
          if (family == AF_INET) {
            struct sockaddr_in *sa4 = (struct sockaddr_in *)ua->Address.lpSockaddr;
            if (inet_ntop(AF_INET, &sa4->sin_addr, ip_str, sizeof(ip_str)) != NULL) {
              int written = snprintf(
                out_buf + offset,
                sizeof(out_buf) - offset,
                "http://%s:%d/\n",
                ip_str,
                (int)port
              );
              if (written > 0 && offset + (size_t)written < sizeof(out_buf)) {
                offset += (size_t)written;
              }
            }
          } else if (family == AF_INET6) {
            struct sockaddr_in6 *sa6 = (struct sockaddr_in6 *)ua->Address.lpSockaddr;
            if (inet_ntop(AF_INET6, &sa6->sin6_addr, ip_str, sizeof(ip_str)) != NULL) {
              int written = snprintf(
                out_buf + offset,
                sizeof(out_buf) - offset,
                "http://[%s]:%d/\n",
                ip_str,
                (int)port
              );
              if (written > 0 && offset + (size_t)written < sizeof(out_buf)) {
                offset += (size_t)written;
              }
            }
          }
        }
      }
    }
    free(addresses);
  }
  if (wsa_ok) {
    WSACleanup();
  }
#else
  struct ifaddrs *ifaddr = NULL;
  if (getifaddrs(&ifaddr) == 0 && ifaddr != NULL) {
    for (struct ifaddrs *ifa = ifaddr; ifa != NULL; ifa = ifa->ifa_next) {
      if (ifa->ifa_addr == NULL) {
        continue;
      }
      int family = ifa->ifa_addr->sa_family;
      char ip_str[INET6_ADDRSTRLEN];
      if (family == AF_INET) {
        struct sockaddr_in *sa4 = (struct sockaddr_in *)ifa->ifa_addr;
        if (inet_ntop(AF_INET, &sa4->sin_addr, ip_str, sizeof(ip_str)) != NULL) {
          int written = snprintf(
            out_buf + offset,
            sizeof(out_buf) - offset,
            "http://%s:%d/\n",
            ip_str,
            (int)port
          );
          if (written > 0 && offset + (size_t)written < sizeof(out_buf)) {
            offset += (size_t)written;
          }
        }
      } else if (family == AF_INET6) {
        struct sockaddr_in6 *sa6 = (struct sockaddr_in6 *)ifa->ifa_addr;
        if (inet_ntop(AF_INET6, &sa6->sin6_addr, ip_str, sizeof(ip_str)) != NULL) {
          int written = snprintf(
            out_buf + offset,
            sizeof(out_buf) - offset,
            "http://[%s]:%d/\n",
            ip_str,
            (int)port
          );
          if (written > 0 && offset + (size_t)written < sizeof(out_buf)) {
            offset += (size_t)written;
          }
        }
      }
    }
    freeifaddrs(ifaddr);
  }
#endif

  return hsu_copy_cstr(out_buf);
}
