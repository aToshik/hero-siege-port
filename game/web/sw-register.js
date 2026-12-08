// Регистрация сервис-воркера и тихое обновление: новая версия подтягивается сама,
// страница перезагружается только когда игрок в меню/на паузе (window.lmIdle ставит игра), не посреди забега.
(function(){
  if (!('serviceWorker' in navigator) || !/^https?:$/.test(location.protocol)) return;
  var pending = false, hadCtl = !!navigator.serviceWorker.controller, reloaded = false;
  function reloadIfIdle(){
    if (!pending || reloaded) return;
    if (window.lmIdle === false) return; // идёт забег
    reloaded = true; location.reload();
  }
  navigator.serviceWorker.addEventListener('controllerchange', function(){
    if (!hadCtl) { hadCtl = true; return; } // первая установка, перезагрузка не нужна
    pending = true; reloadIfIdle();
  });
  setInterval(reloadIfIdle, 3000);
  window.addEventListener('load', function(){
    navigator.serviceWorker.register('sw.js', {updateViaCache: 'none'}).then(function(reg){
      function check(){ reg.update().catch(function(){}); }
      setInterval(check, 10 * 60 * 1000);
      document.addEventListener('visibilitychange', function(){ if (!document.hidden) check(); });
    }).catch(function(){});
  });
  // Аварийный сброс: ?reset в адресе удаляет сервис-воркер и кэши
  if (/[?&]reset\b/.test(location.search)) {
    navigator.serviceWorker.getRegistrations().then(function(rs){ return Promise.all(rs.map(function(r){ return r.unregister(); })); })
      .then(function(){ return caches.keys(); }).then(function(ks){ return Promise.all(ks.map(function(k){ return caches.delete(k); })); })
      .then(function(){ location.replace(location.pathname); });
  }
})();
