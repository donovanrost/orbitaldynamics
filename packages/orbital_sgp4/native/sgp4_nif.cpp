// Vallado et al., https://celestrak.org/publications/AIAA/2006-6753/
#include "vallado/SGP4.h"
#include <cmath>
#include <cstdint>
#include <cstring>
#include <erl_nif.h>
#include <limits>

namespace {
using Term = ERL_NIF_TERM;
struct Model {
  elsetrec record;
  double utc;
};
ErlNifResourceType *type;
constexpr double max_minutes = 2000000;
constexpr unsigned time_error = 255;
constexpr unsigned numerical_error = 254;
static_assert(std::numeric_limits<double>::is_iec559 && sizeof(double) == 8);

Term atom(ErlNifEnv *env, const char *name) {
  return enif_make_atom(env, name);
}
Term error(ErlNifEnv *env, unsigned code) {
  return enif_make_tuple2(env, atom(env, "error"), enif_make_uint(env, code));
}
int load(ErlNifEnv *env, void **, Term) {
  type = enif_open_resource_type(env, nullptr, "sgp4_model_v1", nullptr,
                                 ERL_NIF_RT_CREATE, nullptr);
  return type ? 0 : -1;
}
Model *model(ErlNifEnv *env, Term term) {
  void *ptr;
  return enif_get_resource(env, term, type, &ptr) ? static_cast<Model *>(ptr)
                                                  : nullptr;
}
Term init(ErlNifEnv *env, int, const Term args[]) {
  int gravity, mode, count;
  double utc, x[10];
  const Term *inputs;
  if (!enif_get_int(env, args[0], &gravity) || gravity < 0 || gravity > 2 ||
      !enif_get_int(env, args[1], &mode) || (mode != 'a' && mode != 'i') ||
      !enif_get_double(env, args[2], &utc) || !std::isfinite(utc) ||
      !enif_get_tuple(env, args[3], &count, &inputs) || count != 10)
    return enif_make_badarg(env);
  for (int i = 0; i < count; ++i)
    if (!enif_get_double(env, inputs[i], &x[i]) || !std::isfinite(x[i]))
      return enif_make_badarg(env);
  Model initial{};
  initial.utc = utc;
  auto &rec = initial.record;
  // The catalog identifier is metadata in Elixir. The C field has room for five
  // characters.
  SGP4Funcs::sgp4init(static_cast<gravconsttype>(gravity), mode, "00000", x[0],
                      x[1], x[2], x[3], x[4], x[5], x[6], x[7], x[8], x[9],
                      rec);
  // Initialization evaluates t=0. That sample can fail even when other epochs succeed.
  if (!std::isfinite(rec.no_unkozai) || !std::isfinite(rec.gsto))
    return error(env, numerical_error);
  auto *ptr = static_cast<Model *>(enif_alloc_resource(type, sizeof(Model)));
  if (!ptr)
    return enif_raise_exception(env, atom(env, "enomem"));
  std::memcpy(ptr, &initial, sizeof(Model));
  Term handle = enif_make_resource(env, ptr);
  enif_release_resource(ptr);
  Term diagnostics = enif_make_tuple5(
      env, enif_make_double(env, rec.no_unkozai),
      enif_make_double(env, rec.gsto),
      atom(env, rec.method == 'd' ? "deep_space" : "near_earth"),
      enif_make_int(env, rec.irez), enif_make_int(env, rec.isimp));
  return enif_make_tuple4(env, atom(env, "ok"), handle, diagnostics, enif_make_int(env, rec.error));
}
unsigned evaluate(elsetrec &rec, double minutes, double state[6]) {
  if (!(std::abs(minutes) <= max_minutes))
    return time_error;
  SGP4Funcs::sgp4(rec, minutes, state, state + 3);
  if (rec.error)
    return rec.error;
  for (int i = 0; i < 6; ++i)
    if (!std::isfinite(state[i]))
      return numerical_error;
  return 0;
}
Term vector(ErlNifEnv *env, const double *v) {
  return enif_make_tuple3(env, enif_make_double(env, v[0]),
                          enif_make_double(env, v[1]),
                          enif_make_double(env, v[2]));
}
Term scalar(ErlNifEnv *env, int, const Term args[]) {
  Model *m = model(env, args[0]);
  double minutes, state[6];
  if (!m || !enif_get_double(env, args[1], &minutes))
    return enif_make_badarg(env);
  auto rec = m->record;
  if (unsigned code = evaluate(rec, minutes, state))
    return error(env, code);
  return enif_make_tuple2(
      env, atom(env, "ok"),
      enif_make_tuple2(env, vector(env, state), vector(env, state + 3)));
}
Term propagate(ErlNifEnv *env, int argc, const Term args[]) {
  Model *m = model(env, args[0]);
  double minutes;
  if (!m || !enif_get_double(env, args[1], &minutes))
    return enif_make_badarg(env);
  if (m->record.irez && std::abs(minutes) > 14400)
    return enif_schedule_nif(env, "sgp4_resonance", ERL_NIF_DIRTY_JOB_CPU_BOUND,
                             scalar, argc, args);
  return scalar(env, argc, args);
}
// Internal epoch/rotation inputs use native endian, and may be unaligned.
double read_double(const unsigned char *bytes) {
  double value;
  std::memcpy(&value, bytes, 8);
  return value;
}
void write_le(unsigned char *dest, uint64_t bits) {
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
  bits = __builtin_bswap64(bits);
#endif
  std::memcpy(dest, &bits, 8);
}
void rotate(double state[6], const unsigned char *rotation) {
  double result[6];
  for (int row = 0; row < 3; ++row) {
    double a = read_double(rotation + row * 24),
           b = read_double(rotation + row * 24 + 8),
           c = read_double(rotation + row * 24 + 16);
    for (int j : {0, 3})
      result[row + j] = a * state[j] + b * state[j + 1] + c * state[j + 2];
  }
  double x = read_double(rotation + 72), y = read_double(rotation + 80),
         z = read_double(rotation + 88);
  result[3] -= y * result[2] - z * result[1];
  result[4] -= z * result[0] - x * result[2];
  result[5] -= x * result[1] - y * result[0];
  std::memcpy(state, result, sizeof(result));
}
Term batch(ErlNifEnv *env, int, const Term args[]) {
  unsigned objects;
  ErlNifBinary epochs, rotations;
  if (!enif_get_list_length(env, args[0], &objects) ||
      !enif_inspect_binary(env, args[1], &epochs) || epochs.size % 8 ||
      !enif_inspect_binary(env, args[2], &rotations))
    return enif_make_badarg(env);
  size_t times = epochs.size / 8;
  if ((rotations.size &&
       (rotations.size % 96 || rotations.size / 96 != times)) ||
      (objects && times > SIZE_MAX / 48 / objects))
    return enif_make_badarg(env);
  size_t samples = times * objects;
  Term states, status;
  auto *data = enif_make_new_binary(env, samples * 48, &states);
  auto *codes = enif_make_new_binary(env, samples, &status);
  if (samples && (!data || !codes))
    return enif_raise_exception(env, atom(env, "enomem"));
  Term list = args[0], item;
  size_t index = 0;
  while (enif_get_list_cell(env, list, &item, &list)) {
    auto *m = model(env, item);
    if (!m)
      return enif_make_badarg(env);
    auto rec = m->record;
    for (size_t t = 0; t < times; ++t, ++index) {
      double state[6];
      codes[index] = evaluate(
          rec, (read_double(epochs.data + 8 * t) - m->utc) / 60, state);
      if (!codes[index] && rotations.size)
        rotate(state, rotations.data + 96 * t);
      for (int j = 0; j < 6; ++j) {
        uint64_t bits = UINT64_C(0x7ff8000000000000);
        if (!codes[index])
          std::memcpy(&bits, state + j, 8);
        write_le(data + index * 48 + j * 8, bits);
      }
    }
  }
  return enif_make_tuple2(env, states, status);
}
Term build(ErlNifEnv *env, int, const Term[]) {
  return enif_make_tuple2(env,
                          enif_make_string(env, __VERSION__, ERL_NIF_LATIN1),
                          enif_make_uint(env, sizeof(Model)));
}
ErlNifFunc functions[] = {{"init", 4, init, 0},
                          {"propagate", 2, propagate, 0},
                          {"batch", 3, batch, ERL_NIF_DIRTY_JOB_CPU_BOUND},
                          {"build", 0, build, 0}};
} // namespace
ERL_NIF_INIT(Elixir.Orbital.Sgp4.Native, functions, load, nullptr, nullptr,
             nullptr)
