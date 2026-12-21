#include "json_lite.hpp"
#include <cassert>
#include <cstdio>
int main(){
  json_lite::Value v;
  assert(json_lite::parse(R"({"seq":3,"reflex":{"mode":"boost","fpsLimit":141,"frameWarp":false},"overlay":{"gpuUsage":true},"arr":[1,2,{"x":"a\"b"}]})", v));
  assert(v["reflex"]["mode"].as_string("") == "boost");
  assert(v["reflex"]["fpsLimit"].as_number(0) == 141);
  assert(v["overlay"]["gpuUsage"].as_bool(false));
  assert(v["missing"]["x"].as_number(7) == 7);
  assert(v["arr"].a.size()==3 && v["arr"].a[2]["x"].as_string("")=="a\"b");
  json_lite::Value bad;
  assert(!json_lite::parse("{\"a\":", bad));
  assert(!json_lite::parse("[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[1]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]]", bad));
  assert(!json_lite::parse("{} trailing", bad));
  assert(json_lite::quote("a\"\\\n") == "\"a\\\"\\\\\\u000a\"");
  puts("json_lite ok");
}
