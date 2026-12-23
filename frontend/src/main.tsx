import React from 'react';
import ReactDOM from 'react-dom/client';
import { App } from './App';
import './styles/fonts.css';
import './index.css';
import { isLinux } from './lib/bridge';
import { installEnteredMarks } from './lib/motion';
import { installAutoHideScrollbars } from './lib/scrollbars';

if (isLinux()) document.documentElement.setAttribute('data-platform', 'linux');
installEnteredMarks();
installAutoHideScrollbars();

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>,
);
