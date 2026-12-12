// One persistent, offline recognizer. stdin is a length in samples followed
// by mono Float32 at 16 kHz. Each utterance returns a single line of UTF-8.
#include "sherpa-onnx/c-api/c-api.h"
#include <iostream>
#include <string>
#include <vector>
int main(int argc, char **argv) {
  if (argc != 2) return 2;
  const auto base = std::string(argv[1]) + "/gigaam_v3_e2e_rnnt_";
  const auto encoder = base+"encoder_int8.onnx", decoder = base+"decoder.onnx",
             joint = base+"joint.onnx", tokens = base+"tokens.txt";
  SherpaOnnxOfflineRecognizerConfig config{};
  config.feat_config.sample_rate = 16000;
  config.feat_config.feature_dim = 64;
  auto &model = config.model_config;
  model.transducer.encoder = encoder.c_str();
  model.transducer.decoder = decoder.c_str();
  model.transducer.joiner = joint.c_str();
  model.tokens = tokens.c_str();
  model.model_type = "nemo_transducer";
  model.num_threads = 3;
  model.provider = "cpu";
  config.decoding_method = "greedy_search";
  auto *asr = SherpaOnnxCreateOfflineRecognizer(&config);
  if (!asr) return 3;
  uint32_t count;
  while (std::cin.read(reinterpret_cast<char*>(&count), sizeof(count))) {
    if (!count || count > 16000*30) return 4;
    std::vector<float> samples(count);
    if (!std::cin.read(reinterpret_cast<char*>(samples.data()), count*sizeof(float))) break;
    auto *stream = SherpaOnnxCreateOfflineStream(asr);
    if (!stream) return 5;
    SherpaOnnxAcceptWaveformOffline(stream, 16000, samples.data(), count);
    SherpaOnnxDecodeOfflineStream(asr, stream);
    auto *r = SherpaOnnxGetOfflineStreamResult(stream);
    if (!r) return 6;
    std::string text = r->text ? r->text : "";
    for (char &c : text) if (c == '\n' || c == '\r') c = ' ';
    std::cout << text << std::endl;
    SherpaOnnxDestroyOfflineRecognizerResult(r);
    SherpaOnnxDestroyOfflineStream(stream);
  }
  SherpaOnnxDestroyOfflineRecognizer(asr);
}
