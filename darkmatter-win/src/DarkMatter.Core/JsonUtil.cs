using Newtonsoft.Json;
using Newtonsoft.Json.Serialization;

namespace DarkMatter.Core
{
    public static class JsonUtil
    {
        public static readonly JsonSerializerSettings Compact = new JsonSerializerSettings
        {
            ContractResolver = new CamelCasePropertyNamesContractResolver(),
            NullValueHandling = NullValueHandling.Include,
            Formatting = Formatting.None
        };

        public static readonly JsonSerializerSettings Pretty = new JsonSerializerSettings
        {
            ContractResolver = new CamelCasePropertyNamesContractResolver(),
            NullValueHandling = NullValueHandling.Include,
            Formatting = Formatting.Indented
        };

        private static readonly JsonSerializerSettings ReadSettings = new JsonSerializerSettings
        {
            ContractResolver = new CamelCasePropertyNamesContractResolver(),
            NullValueHandling = NullValueHandling.Ignore,
            MissingMemberHandling = MissingMemberHandling.Ignore,
            DateParseHandling = DateParseHandling.None
        };

        public static string ToJson(object value)
        {
            return JsonConvert.SerializeObject(value, Compact);
        }

        public static string ToPrettyJson(object value)
        {
            return JsonConvert.SerializeObject(value, Pretty);
        }

        public static T FromJson<T>(string json)
        {
            return JsonConvert.DeserializeObject<T>(json, ReadSettings);
        }
    }
}
